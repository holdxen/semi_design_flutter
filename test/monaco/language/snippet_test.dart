import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet.dart';

void main() {
  test('plain text and simple tab stops', () {
    final Snippet snippet = SnippetParser.parse('hello \$1 world');
    expect(snippet.text, 'hello  world');
    final SnippetTabStop stop = snippet.tabStops.single;
    expect(stop.index, 1);
    expect(stop.start, 6);
    expect(stop.end, 6);
  });

  test('placeholders contribute text and span the placeholder range', () {
    final Snippet snippet = SnippetParser.parse('a \${1:foo} b');
    expect(snippet.text, 'a foo b');
    expect(snippet.tabStops.single.index, 1);
    expect(snippet.tabStops.single.start, 2);
    expect(snippet.tabStops.single.end, 5);
  });

  test('final tab stop and escaped literals', () {
    final Snippet snippet = SnippetParser.parse(r'\$1 then $0');
    expect(snippet.text, r'$1 then ');
    expect(snippet.tabStops.single.index, 0);
  });

  test('variables substitute from the provided map and keep defaults', () {
    final Snippet snippet = SnippetParser.parse(
      r'$TM_FILENAME in ${TM_DIRECTORY:dir}',
      variables: const <String, String>{
        'TM_FILENAME': 'a.dart',
        'TM_DIRECTORY': '/x',
      },
    );
    expect(snippet.text, 'a.dart in /x');

    final Snippet unknown = SnippetParser.parse(r'$UNKNOWN');
    expect(unknown.text, r'$UNKNOWN');
  });

  test('nested placeholders keep recursive stops', () {
    final Snippet snippet = SnippetParser.parse('\${1:a \${2:b} c}');
    expect(snippet.text, 'a b c');
    expect(snippet.stopAt(1)!.start, 0);
    expect(snippet.stopAt(1)!.end, 5);
    expect(snippet.stopAt(2)!.start, 2);
    expect(snippet.stopAt(2)!.end, 3);
  });

  test('mirrors use the first nonempty default, even before it appears', () {
    final Snippet snippet = SnippetParser.parse(
      r'$1 ${1:prog} ${1:other} ${1}',
    );

    expect(snippet.text, 'prog prog prog prog');
    expect(_ranges(snippet), [(1, 0, 4), (1, 5, 9), (1, 10, 14), (1, 15, 19)]);
  });

  test('mirroring a nested placeholder repeats all its ranges', () {
    final Snippet snippet = SnippetParser.parse(
      r'${3:nest1 ${1:nest2 ${2:nest3}}} $3',
    );

    expect(snippet.text, 'nest1 nest2 nest3 nest1 nest2 nest3');
    expect(_ranges(snippet), [
      (3, 0, 17),
      (1, 6, 17),
      (2, 12, 17),
      (3, 18, 35),
      (1, 24, 35),
      (2, 30, 35),
    ]);
  });

  test('nested references expand without following cycles indefinitely', () {
    expect(
      SnippetParser.parse(r'${1:prog}: ${2:$1.cc} - $2').text,
      'prog: prog.cc - prog.cc',
    );
    expect(SnippetParser.parse(r'${1:$1.one} <> $1').text, '.one <> .one');
  });

  test('choices insert the first option and retain choices for mirrors', () {
    final Snippet snippet = SnippetParser.parse(
      r'$1 console.log(${1|not\, not,\| five,esc\\aping,\$1|});$0',
    );

    expect(snippet.text, 'not, not console.log(not, not);');
    expect(_ranges(snippet), [(1, 0, 8), (1, 21, 29), (0, 31, 31)]);
    for (final SnippetTabStop stop in snippet.tabStops.take(2)) {
      expect(stop.choices, ['not, not', '| five', r'esc\aping', r'\$1']);
    }
    expect(snippet.tabStops.last.choices, isEmpty);
  });

  test('malformed choices and choices at index zero are ordinary text', () {
    const String source = r'${1|one,two,three,|} ${0|choice|} ${1|one,';
    final Snippet snippet = SnippetParser.parse(source);

    expect(snippet.text, source);
    expect(snippet.tabStops, isEmpty);
  });

  test('only dollar, closing brace, and backslash are escaped in text', () {
    final Snippet snippet = SnippetParser.parse(r'${1:{\}\$\\\,\|\q} $0');

    expect(snippet.text, r'{}$\\,\|\q ');
    expect(_ranges(snippet), [(1, 0, 10), (0, 11, 11)]);
  });

  test(
    'variables use verbatim values and recursively parse missing defaults',
    () {
      final Snippet snippet = SnippetParser.parse(
        r'${1:${TM_FILENAME} $TM_FILENAME ${EMPTY:${9:hidden}}'
        r'${MISSING:${2:fallback}}} $2 $UNKNOWN ${UNKNOWN}',
        variables: const {'TM_FILENAME': r'$7}', 'EMPTY': ''},
      );

      expect(snippet.text, r'$7} $7} fallback fallback $UNKNOWN ${UNKNOWN}');
      expect(_ranges(snippet), [(1, 0, 16), (2, 8, 16), (2, 17, 25)]);
    },
  );

  test('unsupported transforms stay literal, including format references', () {
    const String source =
        r'${TM_FILENAME/(.*)\..+$/$1/} ${1/(.+)/${1:/upcase}/}';
    final Snippet snippet = SnippetParser.parse(source);

    expect(snippet.text, source);
    expect(snippet.tabStops, isEmpty);
  });
}

List<(int, int, int)> _ranges(Snippet snippet) => snippet.tabStops
    .map((SnippetTabStop stop) => (stop.index, stop.start, stop.end))
    .toList();
