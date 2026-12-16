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
}
