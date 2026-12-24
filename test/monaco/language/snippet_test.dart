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

  test('toResolvedTemplateString materializes variables and keeps flags', () {
    // Port extension used by `SnippetSession.applyEdits`: upstream parses all
    // edit fragments into one marker tree and resolves each newly parsed
    // variable once (`preExistingVariables`, `snippetSession.ts:636-647`), so
    // an already resolved variable is a plain `Text` child
    // (`snippetParser.ts:496-505`). The port round-trips fragments through
    // snippet syntax, so it writes the resolved text and keeps every transform
    // flag on placeholders instead of `${NAME:value}` / i,g only.
    final Snippet withVariable = SnippetParser.parse(
      r'${FOO/a/x/gy}${1/b?/x/gy}',
      variables: const <String, String>{'FOO': 'ab'},
    );
    expect(withVariable.text, 'xb');
    expect(
      withVariable.toResolvedTemplateString(),
      r'xb${1/b?/x/gy}',
    );

    // A resolved value is escaped like upstream `Text.toTextmateString`
    // (`snippetParser.ts:213-217`) so the later fragment parse cannot treat
    // the value's `$`, `}` or `\` as snippet syntax.
    expect(
      SnippetParser.parse(
        r'${FOO}',
        variables: const <String, String>{'FOO': r'x$1y'},
      ).toResolvedTemplateString(),
      r'x\$1y',
    );

    // Variable defaults are pre-existing children while the variable is
    // unresolved, so materializing keeps the text the variable renders as: a
    // default is kept, an unresolvable variable without a default is empty.
    expect(
      SnippetParser.parse(
        r'${1:${UNKNOWN:fallback}}$2',
      ).toResolvedTemplateString(),
      r'${1:fallback}$2',
    );
    expect(
      SnippetParser.parse(r'${1:$UNKNOWN}').toResolvedTemplateString(),
      r'${1:}',
    );
    expect(
      SnippetParser.parse(r'a${UNKNOWN}b').toResolvedTemplateString(),
      'ab',
    );
  });

  test(
    'toResolvedTemplateString keeps a transform on a backfilled placeholder',
    () {
      // `fillInIncompletePlaceholder` copies `${1:a}`'s children into the
      // transform placeholder of the same index (upstream
      // `snippetParser.ts:676-730`).
      // Snippet syntax has no `${1:a/transform/}` form — the parser reads the
      // slash as default text, upstream's parser included — so the applyEdits
      // transport serialization writes a backfilled transform placeholder
      // without its copied children; re-parsing the serialized template
      // backfills them from the place that supplied the default and keeps the
      // transform. Without this, `SnippetSession.applyEdits` lost the transform
      // (and its Tab-move multiline re-indentation) for templates like upstream
      // #103818 `'${1:a}-${1/(.*)/\n\t$1/}$0'`.
      final Snippet parsed = SnippetParser.parse(
        r'${1:a}-${1/(.*)/' '\n\t' r'$1/}$0',
      );
      expect(parsed.text, 'a-a');
      expect(parsed.tabStops.length, 3);
      expect(parsed.tabStops[1].transform, isNotNull);
      final String serialized = parsed.toResolvedTemplateString();
      // Format-string group references serialize in their `${1}` form.
      expect(serialized, r'${1:a}-${1/(.*)/' '\n\t' r'${1}/}$0');

      final Snippet reparsed = SnippetParser.parse(serialized);
      expect(reparsed.text, 'a-a');
      expect(reparsed.tabStops.length, 3);
      expect(reparsed.tabStops[1].transform, isNotNull);
      expect(reparsed.tabStops[1].transform!.pattern, '(.*)');
      expect(reparsed.tabStops[1].transform!.resolve('bbb'), '\n\tbbb');
    },
  );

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
    // `m`, `s`, `u`, `y`, `d` and `v` are valid flags but are dropped by the
    // upstream serializer as well (`snippetParser.ts:355-357`).
    expect(
      SnippetParser.parse(r'${1/a/x/gimsyvd}').toTextmateString(),
      r'${1/a/x/ig}',
    );
  });

  test('transform regexp supports i/m/s/u like JS RegExp', () {
    // upstream `snippetParser.ts:1052` compiles the transform with the JS
    // `RegExp` constructor, so `i`, `m`, `s` and `u` change matching exactly
    // as they do in JavaScript.
    String resolve(String source, String input) =>
        SnippetParser.parse(source).stopAt(1)!.transform!.resolve(input);

    expect(resolve(r'${1/a/x/i}', 'A'), 'x');
    expect(resolve(r'${1/a/x/}', 'A'), 'A');

    expect(resolve(r'${1/^b/x/m}', 'a\nb'), 'a\nx');
    expect(resolve(r'${1/^b/x/}', 'a\nb'), 'a\nb');

    expect(resolve(r'${1/./x/s}', '\n'), 'x');
    expect(resolve(r'${1/./x/}', '\n'), '\n');

    expect(resolve(r'${1/./x/u}', '😀'), 'x');
    // Without `u`, JS `.` replaces only the high surrogate of an astral
    // character (the low surrogate is left behind).
    expect(resolve(r'${1/./x/}', '😀'), 'x${String.fromCharCode(0xDE00)}');
    expect(resolve(r'${1/\p{L}+/x/u}', 'abcé'), 'x');
    expect(resolve(r'${1/\p{L}+/x/}', 'abcé'), 'abcé');
  });

  test('transform regexp accepts combined JS flags', () {
    // upstream `new RegExp` accepts the flags in any order.
    String resolve(String source, String input) =>
        SnippetParser.parse(source).stopAt(1)!.transform!.resolve(input);

    expect(resolve(r'${1/a/x/gim}', 'A\na'), 'x\nx');
    // Every flag Dart can map directly, including `y` and `d`, in one string.
    expect(resolve(r'${1/a/x/gimsuy}', 'A'), 'x');
    // `v` cannot be combined with `u`, but works with the other flags.
    expect(resolve(r'${1/a/x/gimsydv}', 'A'), 'x');
    expect(resolve(r'${1/a/x/gimsvyd}', 'A'), 'x');
    // `y` + `d` keeps the sticky anchor but has no visible indices.
    expect(resolve(r'${1/a/x/yd}', 'a'), 'x');
    expect(resolve(r'${1/a/x/yd}', 'ba'), 'ba');
  });

  test(
    'transform regexp rejects invalid and duplicate flags like new RegExp',
    () {
      // upstream `_parseTransform` catches the `SyntaxError` from `new RegExp`
      // and lets the whole construct fall back to literal text
      // (`snippetParser.ts:1050-1057`, snippetParser.test.ts "Parser, variable
      // transforms": `GMI` and `funky` are not flags).
      const List<String> sources = <String>[
        // Duplicate flags are a SyntaxError in JS (the port used to accept
        // them silently).
        r'${1/a/x/gg}',
        r'${1/a/x/ii}',
        r'${1/a/x/mm}',
        r'${1/a/x/ss}',
        r'${1/a/x/uu}',
        r'${1/a/x/yy}',
        r'${1/a/x/dd}',
        r'${1/a/x/vv}',
        // `u` and `v` cannot be combined.
        r'${1/a/x/uv}',
        r'${1/a/x/vu}',
        // Unknown letters, uppercase letters and whitespace.
        r'${1/a/x/x}',
        r'${1/a/x/GMI}',
        r'${1/a/x/gmi?}',
        r'${1/a/x/g i}',
      ];
      for (final String source in sources) {
        final Snippet parsed = SnippetParser.parse(source);
        expect(parsed.text, source, reason: 'fallback text for $source');
        expect(parsed.tabStops, isEmpty, reason: 'no placeholder for $source');
      }
    },
  );

  test('transform regexp y flag emulates sticky matching', () {
    // upstream compiles `y` with `new RegExp`; `Transform.resolve` calls
    // `String.prototype.replace`, so the match must start at the regexp's
    // `lastIndex` (0 initially). Node/JS reference values are used below.
    String resolve(String source, String input) =>
        SnippetParser.parse(source).stopAt(1)!.transform!.resolve(input);

    // Non-global sticky: one attempt at index 0. A later match is not used.
    expect(resolve(r'${1/a/x/y}', 'ab'), 'xb');
    expect(resolve(r'${1/a/x/y}', 'ba'), 'ba');
    // Sticky is not "search from the next character".
    expect(resolve(r'${1/b/x/y}', 'abc'), 'abc');
    // Lookbehind still sees text before `lastIndex` (index 0 here fails).
    expect(resolve(r'${1/(?<=a)b/x/y}', 'ab'), 'ab');
    expect(resolve(r'${1/(?<=a)b/x/y}', 'b'), 'b');

    // Global sticky: continue from the end of each match, stop at the first
    // position that does not match and leave the rest of the string alone.
    expect(resolve(r'${1/a/x/gy}', 'aab'), 'xxb');
    expect(resolve(r'${1/a/x/gy}', 'aba'), 'xba');
    expect(resolve(r'${1/b/x/gy}', 'abc'), 'abc');
    expect(resolve(r'${1/a/x/gy}', 'ba'), 'ba');

    // Empty matches advance by one position (`String.prototype.replace`),
    // with `u`/`v` skipping a surrogate pair.
    expect(resolve(r'${1/b?/x/gy}', 'abc'), 'xaxxcx');
    expect(resolve(r'${1/(?:)/x/gyu}', 'a😀b'), 'xax😀xbx');
    expect(resolve(r'${1/./x/gyu}', '😀😀'), 'xx');

    // `^` still anchors to the string/line start, not to the sticky index.
    expect(resolve(r'${1/^a/x/gym}', 'aa\na'), 'xa\na');
    expect(resolve(r'${1/^a/x/gy}', 'aa\na'), 'xa\na');
  });

  test('transform regexp keeps sticky lastIndex across resolve calls', () {
    // `Transform.resolve` reuses `this.regexp` (`snippetParser.ts:320-337`).
    // A JS RegExp with `y` (no `g`) keeps lastIndex after a successful
    // non-global replace and reads it on the next `replace`; a failed attempt
    // resets it to 0, an empty match leaves it unchanged. Agent refs:
    // `/a/y` on "ab": "xb" (lastIndex 1), "ab" (0), "xb" (1).
    final SnippetTransform sticky = SnippetParser.parse(r'${1/a/x/y}')
        .stopAt(1)!
        .transform!;
    expect(sticky.resolve('ab'), 'xb');
    expect(sticky.resolve('ab'), 'ab');
    expect(sticky.resolve('ab'), 'xb');

    // A non-empty match stores its end as lastIndex; an empty match does not
    // advance it for a non-global replace.
    final SnippetTransform optional = SnippetParser.parse(r'${1/a?/x/y}')
        .stopAt(1)!
        .transform!;
    expect(optional.resolve('b'), 'xb');
    expect(optional.resolve('b'), 'xb');
    expect(optional.resolve('a'), 'x');
    expect(optional.resolve('a'), 'ax');

    // Global sticky resets lastIndex to 0 for each replace.
    final SnippetTransform globalSticky = SnippetParser.parse(r'${1/a/x/gy}')
        .stopAt(1)!
        .transform!;
    expect(globalSticky.resolve('aab'), 'xxb');
    expect(globalSticky.resolve('aab'), 'xxb');
  });

  test('sticky variable transforms replay from a fresh lastIndex', () {
    // upstream order is parse -> adjustWhitespace -> resolveVariables once
    // (`snippetSession.ts:554-575`). The port resolves variables eagerly in
    // `SnippetParser.parse` and replays them from the unresolved tree in
    // `adjustSnippetWhitespace`, so the replay must not inherit the sticky
    // `lastIndex` left by the eager resolution.
    final Snippet parsed = SnippetParser.parse(
      r'${FOO/a/x/y}',
      variables: const <String, String>{'FOO': 'ab'},
    );
    expect(parsed.text, 'xb');
    final Snippet adjusted = adjustSnippetWhitespace(
      parsed,
      lineLeadingWhitespace: '',
      tabSize: 4,
      insertSpaces: true,
    );
    expect(adjusted.text, 'xb');
    // Replaying again is deterministic as well.
    expect(
      adjustSnippetWhitespace(
        adjusted,
        lineLeadingWhitespace: '',
        tabSize: 4,
        insertSpaces: true,
      ).text,
      'xb',
    );
  });

  test(
    'transform regexp d flag (hasIndices) is accepted and has no effect',
    () {
      // upstream compiles `d` with `new RegExp`; `hasIndices` only adds an
      // `indices` array to match results, which `Transform._replace` never
      // reads, so all transform outputs are unchanged.
      expect(
        SnippetParser.parse(r'${1/(a)(b)/${2}${1}/d}')
            .stopAt(1)!
            .transform!
            .resolve('ab'),
        'ba',
      );
      expect(
        SnippetParser.parse(r'${1/(a)(b)/${2}${1}/}')
            .stopAt(1)!
            .transform!
            .resolve('ab'),
        'ba',
      );
      expect(
        SnippetParser.parse(r'${1/a/x/gd}').stopAt(1)!.transform!.resolve('aa'),
        'xx',
      );
      expect(
        SnippetParser.parse(r'${1/a/x/d}').stopAt(1)!.transform!.resolve('ba'),
        'bx',
      );
      // `d` is dropped by upstream `toTextmateString` (only i/g survive).
      expect(
        SnippetParser.parse(r'${1/a/x/d}').toTextmateString(),
        r'${1/a/x/}',
      );
      expect(
        SnippetParser.parse(r'${1/a/x/gd}').toTextmateString(),
        r'${1/a/x/g}',
      );
    },
  );

  test('transform regexp v flag supports u-equivalent patterns', () {
    // upstream `new RegExp(pattern, 'v')` accepts `v` (unicodeSets). Dart's
    // RegExp has no unicodeSets engine, so patterns whose v and u semantics
    // coincide are compiled with `unicode: true` (`u`).
    String resolve(String source, String input) =>
        SnippetParser.parse(source).stopAt(1)!.transform!.resolve(input);

    expect(resolve(r'${1/a/x/v}', 'a'), 'x');
    // `v` is not sticky: without `y` the first match anywhere is replaced.
    expect(resolve(r'${1/a/x/v}', 'ba'), 'bx');
    expect(resolve(r'${1/\p{L}+/x/v}', 'abcé'), 'x');
    expect(resolve(r'${1/[\p{L}]/x/v}', 'é'), 'x');
    expect(resolve(r'${1/a/x/gimsvyd}', 'A'), 'x');
    // `&&` outside a character class is literal in v mode too.
    expect(resolve(r'${1/a&&b/x/v}', 'a&&b'), 'x');
    // `[^...]` is the same as u mode for single code points.
    expect(resolve(r'${1/[^a]/x/v}', 'a'), 'a');
    expect(resolve(r'${1/[^a]/x/v}', 'b'), 'x');
  });

  test('transform regexp v flag rejects unicodeSets-only semantics with fallback', () {
    // Upstream accepts these with `new RegExp(..., 'v')` (Node v26 reference).
    // Dart's engine cannot reproduce v-only set notation, `\q{...}` / string
    // property escapes, or the v-mode case folding of `\p`/`\P` under `i`
    // (`/\p{ASCII}/iu` matches the Kelvin sign and long s, `iv` does not).
    // Rather than silently applying u semantics, the port rejects them and
    // `_parseTransform` falls back to literal text.
    const List<String> sources = <String>[
      // v-only set intersection / subtraction and nested class operands.
      r'${1/[a&&b]/x/v}',
      r'${1/[[a-z]--[aeiou]]/x/v}',
      r'${1/[\p{ASCII}&&\p{Alpha}]/x/v}',
      // v-only class string literal and property of strings.
      r'${1/[\q{ab}]/x/v}',
      r'${1/\p{RGI_Emoji}/x/v}',
      // v + i + property escapes: case folding differs from u (conservatively
      // rejected even where a particular property happens to agree).
      r'${1/\p{ASCII}/x/iv}',
      r'${1/\p{L}/x/iv}',
    ];
    for (final String source in sources) {
      final Snippet parsed = SnippetParser.parse(source);
      expect(parsed.text, source, reason: 'fallback text for $source');
      expect(parsed.tabStops, isEmpty, reason: 'no placeholder for $source');
    }

    // Port deviation: v-mode strictness for class punctuators is not
    // reproduced. Upstream rejects `[()]` under `v` ("Invalid character in
    // character class"); Dart's u engine accepts it as a literal class, so
    // the transform applies instead of falling back.
    expect(
      SnippetParser.parse(r'${1/[()]/x/v}').stopAt(1)!.transform!.resolve('('),
      'x',
    );
    // Similarly, `[\&]` is valid v syntax but invalid in u mode; Dart's u
    // engine rejects it, so it falls back (safe direction).
    expect(SnippetParser.parse(r'${1/[\&]/x/v}').text, r'${1/[\&]/x/v}');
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
    // injected clock; without a host-injected timezone name
    // `CURRENT_TIMEZONE_NAME` stays omitted (see the resolver tests below).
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

  test('snippet triviality mirrors OneSnippet.isTrivialSnippet', () {
    // Upstream `OneSnippet.isTrivialSnippet` (`snippetSession.ts:227-240`): a
    // snippet is trivial when it has no placeholder or only a final tab stop
    // which is its right-most descendant. `Snippet.isTrivialSnippet` evaluates
    // that predicate on the resolved marker tree.
    expect(SnippetParser.parse('foo').isTrivialSnippet, isTrue);
    expect(SnippetParser.parse(r'foo$0').isTrivialSnippet, isTrue);
    expect(SnippetParser.parse(r'$0').isTrivialSnippet, isTrue);
    // A final tab stop followed by text or a variable is not right-most.
    expect(SnippetParser.parse(r'$0foo').isTrivialSnippet, isFalse);
    expect(SnippetParser.parse(r'$0${UNKNOWN}').isTrivialSnippet, isFalse);
    expect(SnippetParser.parse(r'${UNKNOWN}$0').isTrivialSnippet, isTrue);
    expect(SnippetParser.parse(r'${1:foo}$0').isTrivialSnippet, isFalse);
    // `enforceFinalTabstop` / `insertFinalTabstop` append at the end, so plain
    // text becomes the trivial `plain$0` while any real placeholder stays
    // non-trivial.
    expect(
      SnippetParser.parse('plain', enforceFinalTabstop: true).isTrivialSnippet,
      isTrue,
    );
    expect(
      SnippetParser.parse(r'${1:foo}', insertFinalTabstop: true)
          .isTrivialSnippet,
      isFalse,
    );
  });

  test('tab stops expose the placeholders enclosing them', () {
    // Upstream `TextmateSnippet.enclosingPlaceholders` walks the parent chain;
    // the session uses this for the "placeholders enclosing active
    // placeholders" decoration stickiness in `OneSnippet.move`.
    final Snippet snippet = SnippetParser.parse(
      r'This ${1:is ${2:nested}}.$0',
    );
    expect(snippet.tabStops, hasLength(3));
    final SnippetTabStop outer = snippet.tabStops[0];
    final SnippetTabStop inner = snippet.tabStops[1];
    final SnippetTabStop finalStop = snippet.tabStops[2];
    expect(outer.index, 1);
    expect(outer.enclosingStops, isEmpty);
    expect(inner.index, 2);
    expect(inner.enclosingStops, <SnippetTabStop>[outer]);
    expect(finalStop.index, 0);
    expect(finalStop.enclosingStops, isEmpty);
  });

  test('time resolver provides every CURRENT_* variable and host timezone name', () {
    // upstream `snippetVariables.test.ts:301` "Add time variables for snippets
    // #41631, #43140" asserts that every `CURRENT_*` name resolves. The
    // timezone name is the IANA zone upstream reads from `Intl`; the host
    // injects it here because Dart has no IANA timezone lookup.
    final DateTime now = DateTime(2023, 3, 5, 7, 9, 11, 42);
    final SnippetTimeVariableResolver resolver = SnippetTimeVariableResolver(
      now,
      timezoneName: 'Europe/Berlin',
    );
    const List<String> timeNames = <String>[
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
    ];
    for (final String name in timeNames) {
      expect(resolver.resolve(name), isNotNull, reason: name);
      expect(knownSnippetVariableNames, contains(name));
    }
    expect(resolver.resolve('CURRENT_YEAR'), '2023');
    expect(resolver.resolve('CURRENT_YEAR_SHORT'), '23');
    expect(resolver.resolve('CURRENT_TIMEZONE_NAME'), 'Europe/Berlin');
    expect(resolver.resolve('SELECTION'), isNull);
    expect(resolver.resolve('something'), isNull);

    // Without a host timezone name the IANA variable stays unresolved, so a
    // default is kept like upstream's `undefined` result.
    final SnippetTimeVariableResolver noZone = SnippetTimeVariableResolver(now);
    expect(noZone.resolve('CURRENT_TIMEZONE_NAME'), isNull);
    expect(
      SnippetParser.parse(
        r'${CURRENT_TIMEZONE_NAME:fallback}-$CURRENT_YEAR',
        resolver: noZone,
      ).text,
      'fallback-2023',
    );
    expect(
      SnippetParser.parse(
        r'$CURRENT_TIMEZONE_NAME $CURRENT_HOUR:$CURRENT_MINUTE',
        resolver: resolver,
      ).text,
      'Europe/Berlin 07:09',
    );
  });

  test('snippetTimeVariables includes CURRENT_TIMEZONE_NAME from the host', () {
    final DateTime now = DateTime(2023, 3, 5, 7, 9, 11, 42);
    final Map<String, String> withoutZone = snippetTimeVariables(now);
    final Map<String, String> withZone = snippetTimeVariables(
      now,
      timezoneName: 'Europe/Berlin',
    );
    expect(withoutZone.containsKey('CURRENT_TIMEZONE_NAME'), isFalse);
    expect(withZone['CURRENT_TIMEZONE_NAME'], 'Europe/Berlin');
    expect(withZone.length, withoutZone.length + 1);
    for (final String key in withoutZone.keys) {
      expect(withZone[key], withoutZone[key], reason: key);
    }
    expect(
      SnippetParser.parse(
        r'$CURRENT_TIMEZONE_NAME ${CURRENT_YEAR}-${CURRENT_DATE}',
        variables: withZone,
      ).text,
      'Europe/Berlin 2023-05',
    );
  });

  test('composite host resolver follows upstream delegate order', () {
    // upstream `snippetVariables.test.ts:67` "editor variables, basics" uses
    // `CompositeSnippetVariableResolver([model, selection])`: delegates are
    // tried in order, the first non-undefined answer wins, and an unknown
    // variable stays unresolved.
    final CompositeSnippetVariableResolver resolver =
        CompositeSnippetVariableResolver(<SnippetVariableResolver>[
          const MapSnippetVariableResolver(<String, String>{
            'TM_FILENAME': 'text.txt',
            'CURRENT_TIMEZONE_NAME': 'UTC',
          }),
          SnippetTimeVariableResolver(
            DateTime(2023, 3, 5, 7, 9, 11, 42),
            timezoneName: 'Europe/Berlin',
          ),
        ]);
    expect(resolver.resolve('TM_FILENAME'), 'text.txt');
    // The first delegate wins even where a later delegate defines the name.
    expect(resolver.resolve('CURRENT_TIMEZONE_NAME'), 'UTC');
    expect(resolver.resolve('CURRENT_YEAR'), '2023');
    expect(resolver.resolve('something'), isNull);
    expect(
      SnippetParser.parse(
        r'${TM_FILENAME}|$CURRENT_TIMEZONE_NAME|$CURRENT_YEAR|$something|${something:fallback}',
        resolver: resolver,
      ).text,
      'text.txt|UTC|2023||fallback',
    );
  });

  test('host resolver resolves variables and transforms like upstream', () {
    // upstream `snippetVariables.test.ts:203` "Variable Snippet Transform"
    // (`assertVariableResolve2` uses a resolver returning the variable's own
    // name or a supplied value) and `:374` "creating snippet -
    // format-condition doesn't work #53617".
    const _NameEchoResolver echo = _NameEchoResolver();
    expect(
      SnippetParser.parse(r'${ThisIsAVar/([A-Z]).*(Var)/$2/}', resolver: echo)
          .text,
      'Var',
    );
    expect(
      SnippetParser.parse(
        r'${ThisIsAVar/([A-Z]).*(Var)/$2-${1:/downcase}/}',
        resolver: echo,
      ).text,
      'Var-t',
    );
    expect(
      SnippetParser.parse(r'${Foo/(.*)/${1:+Bar}/img}', resolver: echo).text,
      'Bar',
    );
    expect(
      SnippetParser.parse(
        r'export default class ${TM_FILENAME/(\w+)\.js/$1/g}',
        variables: const <String, String>{'TM_FILENAME': 'FooFile.js'},
        resolver: echo,
      ).text,
      'export default class FooFile',
    );
    expect(
      SnippetParser.parse(
        r'${foobarfoobar/(foo)/${1:+FAR}/g}',
        resolver: echo,
      ).text,
      'FARbarFARbar',
    );
    expect(
      SnippetParser.parse(
        r'${foobarfoobar/(foo)/${1:+FAR}/}',
        resolver: echo,
      ).text,
      'FARbarfoobar',
    );
    expect(
      SnippetParser.parse(
        r'${foobarfoobar/(bazz)/${1:+FAR}/g}',
        resolver: echo,
      ).text,
      'foobarfoobar',
    );
    expect(
      SnippetParser.parse(
        r'${foobarfoobar/(foo)/${2:+FAR}/g}',
        resolver: echo,
      ).text,
      'barbar',
    );
    expect(
      SnippetParser.parse(
        r'${TM_LINE_NUMBER/(10)/${1:?It is:It is not}/} line 10',
        resolver: const MapSnippetVariableResolver(<String, String>{
          'TM_LINE_NUMBER': '10',
        }),
      ).text,
      'It is line 10',
    );
    expect(
      SnippetParser.parse(
        r'${TM_LINE_NUMBER/(10)/${1:?It is:It is not}/} line 10',
        resolver: const MapSnippetVariableResolver(<String, String>{
          'TM_LINE_NUMBER': '11',
        }),
      ).text,
      'It is not line 10',
    );
  });

  test('explicit variables override the host resolver and answers are snapshotted', () {
    final _CountingResolver resolver = _CountingResolver(<String, String>{
      'V': 'from-resolver',
      'W': 'resolved-w',
    });
    final Snippet parsed = SnippetParser.parse(
      r'$V-$W-$W-${A:default}-$A',
      variables: const <String, String>{'V': 'from-map'},
      resolver: resolver,
    );
    expect(parsed.text, 'from-map-resolved-w-resolved-w-default-');
    // The map answers V; the resolver is asked once per distinct other name.
    expect(resolver.calls, <String>['W', 'A']);

    // `adjustSnippetWhitespace` replays resolution from the snapshot, so the
    // host resolver is not asked again (upstream resolves a snippet once).
    final Snippet adjusted = adjustSnippetWhitespace(
      parsed,
      lineLeadingWhitespace: '',
      tabSize: 4,
      insertSpaces: true,
    );
    expect(adjusted.text, parsed.text);
    expect(resolver.calls, <String>['W', 'A']);

    // A resolved variable replaces its default children before the walk
    // descends (upstream `TextmateSnippet.resolveVariables`), so variables
    // nested inside a replaced default are never resolved.
    final _CountingResolver nested = _CountingResolver(<String, String>{
      'A': 'a',
      'B': 'b',
    });
    expect(SnippetParser.parse(r'${A:${B}}', resolver: nested).text, 'a');
    expect(nested.calls, <String>['A']);
  });

  group('SnippetParser.guessNeedsClipboard', () {
    // Upstream `SnippetParser.guessNeedsClipboard` (`snippetParser.ts:662-664`,
    // checkout bfbf12b35b9) is exactly `/\${?CLIPBOARD/.test(template)`.
    // Its signature takes only `template`: there is no regex-override
    // parameter at this upstream revision, so no such case is ported.
    // Oracle: `workbench/contrib/snippets/test/browser/snippetFile.test.ts:66-91`
    // ("Snippet#needsClipboard").
    test('matches the upstream Snippet#needsClipboard oracle', () {
      const List<(String, bool)> cases = <(String, bool)>[
        ('foo\$CLIPBOARD', true),
        (r'${CLIPBOARD}', true),
        (r'foo${CLIPBOARD}bar', true),
        (r'foo$clipboard', false),
        (r'foo${clipboard}', false),
        ('baba', false),
      ];
      for (final (String input, bool expected) in cases) {
        expect(
          SnippetParser.guessNeedsClipboard(input),
          expected,
          reason: 'SnippetParser.guessNeedsClipboard(${_show(input)})',
        );
      }
    });

    test('is the lexical regex: plain, braced, defaults, transforms', () {
      // Both forms upstream matches, anywhere in the template.
      expect(SnippetParser.guessNeedsClipboard(r'$CLIPBOARD'), isTrue);
      expect(SnippetParser.guessNeedsClipboard(r'${CLIPBOARD}'), isTrue);
      // A default / transform inside the braces starts with the same prefix.
      expect(
        SnippetParser.guessNeedsClipboard(r'${CLIPBOARD:fallback}'),
        isTrue,
      );
      expect(
        SnippetParser.guessNeedsClipboard(r'${CLIPBOARD/(foo)/${1:/upcase}/}'),
        isTrue,
      );
      // Multiple occurrences still only answer the boolean question.
      expect(
        SnippetParser.guessNeedsClipboard(
          r'A$CLIPBOARD B${CLIPBOARD:default} C${CLIPBOARD} D$CLIPBOARD',
        ),
        isTrue,
      );
      // A plain template without the character sequence never matches.
      expect(SnippetParser.guessNeedsClipboard('plain text'), isFalse);
      expect(SnippetParser.guessNeedsClipboard('CLIPBOARD'), isFalse);
      expect(SnippetParser.guessNeedsClipboard(r'${CLIPBOAR}'), isFalse);
      expect(SnippetParser.guessNeedsClipboard(r'${ CLIPBOARD }'), isFalse);
    });

    test('other variables do not match', () {
      expect(
        SnippetParser.guessNeedsClipboard(
          r'$TM_FILENAME|$SELECTION|$CURSOR_INDEX|$CURRENT_YEAR|$UUID',
        ),
        isFalse,
      );
      // The regex has no word boundary and no parser awareness: a longer
      // variable name that merely starts with the prefix still matches (a
      // harmless extra read; parsing resolves the real name).
      expect(SnippetParser.guessNeedsClipboard(r'$CLIPBOARD_NOT'), isTrue);
      expect(
        SnippetParser.parse(
          r'$CLIPBOARD_NOT',
          resolver: const _NameEchoResolver(),
        ).text,
        'CLIPBOARD_NOT',
      );
    });

    test(
      r'escaped \$CLIPBOARD matches lexically but parses as literal text',
      () {
        // Upstream's guess is `/\\${?CLIPBOARD/` on the raw template, before
        // parsing, so an escaped literal still reports true (a wasted read).
        // The parser then renders it literally and asks no resolver for it.
        expect(SnippetParser.guessNeedsClipboard(r'\$CLIPBOARD'), isTrue);
        final _CountingResolver resolver = _CountingResolver(<String, String>{
          'CLIPBOARD': 'clip',
        });
        expect(
          SnippetParser.parse(r'\$CLIPBOARD', resolver: resolver).text,
          r'$CLIPBOARD',
        );
        expect(resolver.calls, isEmpty);
      },
    );
  });

  group('whitespace adjustment runs before variable resolution', () {
    test(
      'parse(whitespaceAdjustment:) asks an occurrence-aware resolver after '
      'adjusting the template and passes each occurrence its template indent',
      () {
        // Upstream `createEditsAndSnippetsFromSelections` is
        // parse -> adjustWhitespace -> resolveVariables
        // (`snippetSession.ts:554-575`); `SelectionBasedVariableResolver`
        // reads `variable.snippet` from that adjusted tree
        // (`snippetVariables.ts:123-131`).
        final _OccurrenceResolver resolver = _OccurrenceResolver();
        final Snippet parsed = SnippetParser.parse(
          'A\n\t\$V\nB\n\t\t\$V\nC',
          resolver: resolver,
          whitespaceAdjustment: const SnippetWhitespaceAdjustment(
            lineLeadingWhitespace: '\t',
            tabSize: 4,
            insertSpaces: false,
          ),
        );
        // Adjusted tree: `A\n\t\t$V\n\tB\n\t\t\t$V\n\tC`; the walk's
        // `templateLeadingWhitespace` is `\t\t` before the first `$V` and,
        // after the first resolved `Text` child and the following text marker,
        // `\t\t\t` before the second.
        expect(
          resolver.seen
              .map((SnippetVariableInfo info) => info.templateLeadingWhitespace)
              .toList(),
          <String>['\t\t', '\t\t\t'],
        );
        expect(
          parsed.text,
          'A\n\t\t[\t\t]\n\tB\n\t\t\t[\t\t\t]\n\tC',
        );
      },
    );

    test(
      'a plain name-only resolver keeps the once-per-distinct-name call count '
      'and receives no variable occurrence info',
      () {
        final _CountingResolver resolver = _CountingResolver(<String, String>{
          'V': 'v',
        });
        final Snippet parsed = SnippetParser.parse(
          r'$V/$V',
          resolver: resolver,
          whitespaceAdjustment: const SnippetWhitespaceAdjustment(
            lineLeadingWhitespace: '',
            tabSize: 4,
            insertSpaces: true,
          ),
        );
        expect(parsed.text, 'v/v');
        expect(resolver.calls, <String>['V']);
      },
    );

    test(
      'adjustSnippetWhitespace replay keeps each occurrence resolver answer',
      () {
        // An occurrence resolver can answer two occurrences of the same name
        // differently (`SelectionBasedVariableResolver` reads each variable's
        // template position, `snippetVariables.ts:119-137`). The replay in
        // `adjustSnippetWhitespace` has no resolver and runs on the retained
        // unresolved tree; it must resolve occurrence-by-occurrence from the
        // original answers, not from the name-keyed effective map (which only
        // keeps the last answer, `[\t\t]` for both occurrences here).
        final _OccurrenceResolver resolver = _OccurrenceResolver();
        final Snippet parsed = SnippetParser.parse(
          'A\n\t\$V\nB\n\t\t\$V\nC',
          resolver: resolver,
        );
        expect(
          resolver.seen
              .map((SnippetVariableInfo info) => info.templateLeadingWhitespace)
              .toList(),
          <String>['\t', '\t\t'],
        );
        expect(parsed.text, 'A\n\t[\t]\nB\n\t\t[\t\t]\nC');

        final Snippet replayed = adjustSnippetWhitespace(
          parsed,
          lineLeadingWhitespace: '',
          tabSize: 4,
          insertSpaces: false,
        );
        expect(replayed.text, parsed.text);
      },
    );
  });
}

List<(int, int, int)> _ranges(Snippet snippet) => snippet.tabStops
    .map((SnippetTabStop stop) => (stop.index, stop.start, stop.end))
    .toList();

String _show(String value) => value.replaceAll('\n', r'\n');

class _NameEchoResolver implements SnippetVariableResolver {
  const _NameEchoResolver();

  @override
  String? resolve(String name) => name;
}

class _OccurrenceResolver implements SnippetVariableOccurrenceResolver {
  final List<SnippetVariableInfo> seen = <SnippetVariableInfo>[];

  @override
  String? resolveOccurrence(SnippetVariableInfo variable) {
    seen.add(variable);
    return '[${variable.templateLeadingWhitespace}]';
  }

  @override
  String? resolve(String name) => null;
}

class _CountingResolver implements SnippetVariableResolver {
  _CountingResolver(this.values);

  final Map<String, String> values;
  final List<String> calls = <String>[];

  @override
  String? resolve(String name) {
    calls.add(name);
    return values[name];
  }
}
