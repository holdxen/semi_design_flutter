import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/snippet.dart';

void main() {
  test('probe', () {
    for (final String p in <String>[
      r'$1 baz ${1/foo/bar/}$0',
      r'${1:{}${2:fff}${1/{/}/}',
    ]) {
      final Snippet s = SnippetParser.parse(p);
      // ignore: avoid_print
      print('IN $p');
      for (final SnippetTabStop t in s.tabStops) {
        // ignore: avoid_print
        print('  stop idx=${t.index} ${t.start}..${t.end} transform=${t.transform?.toTextmateString()}');
      }
    }
  });
}
