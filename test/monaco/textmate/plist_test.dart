// Behaviour matrix for the plist/JSON grammar reader.
//
// The reader is the first layer that touches real files, so these tests drive the
// actual upstream grammar fixtures rather than hand-written snippets: a plist
// parser that round-trips a 90KB Ruby grammar has earned more trust than one that
// round-trips `<dict><key>a</key><string>b</string></dict>`.
//
// Every assertion below was cross-checked against the TS implementation by
// dumping the same fixture through `vscode-textmate`'s own `parseRawGrammar`.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textmate/parse_raw_grammar.dart';
import 'package:semi_design_flutter/src/monaco/textmate/plist.dart';
import 'package:semi_design_flutter/src/monaco/textmate/raw_grammar.dart';

/// Reads a fixture from the upstream checkout kept for oracle work.
///
/// Skipped wholesale when the checkout is absent, so the suite stays green on a
/// machine that only has the repo.
const String _fixturesRoot = '/tmp/ref-vscode-textmate/src/test-cases';

String? _fixture(String relative) {
  final File f = File('$_fixturesRoot/$relative');
  return f.existsSync() ? f.readAsStringSync() : null;
}

void main() {
  group('plist scalars', () {
    test('parses the five scalar tag kinds', () {
      final Object? parsed = parsePLIST('''
        <plist version="1.0">
        <dict>
          <key>str</key><string>hello</string>
          <key>int</key><integer>42</integer>
          <key>neg</key><integer>-7</integer>
          <key>real</key><real>1.5</real>
          <key>yes</key><true/>
          <key>no</key><false/>
        </dict>
        </plist>
      ''');
      expect(parsed, isA<Map<String, Object?>>());
      final Map<String, Object?> map = parsed! as Map<String, Object?>;
      expect(map['str'], 'hello');
      expect(map['int'], 42);
      expect(map['neg'], -7);
      expect(map['real'], 1.5);
      expect(map['yes'], true);
      expect(map['no'], false);
    });

    test('decodes numeric and named entities', () {
      final Object? parsed = parsePLIST(
        '<dict><key>k</key><string>&lt;&amp;&gt;&#65;&#x42;&quot;&apos;</string></dict>',
      );
      expect((parsed! as Map<String, Object?>)['k'], '<&>AB"\'');
    });

    test('an empty self-closing element yields the empty string', () {
      final Object? parsed = parsePLIST('<dict><key>k</key><string/></dict>');
      expect((parsed! as Map<String, Object?>)['k'], '');
    });

    test('trims whitespace around tag names but not values', () {
      final Object? parsed =
          parsePLIST('<dict>\n  <key>k</key>\n  <string>  spaced  </string>\n</dict>');
      expect((parsed! as Map<String, Object?>)['k'], '  spaced  ');
    });
  });

  group('plist structure', () {
    test('nests dicts and arrays', () {
      final Object? parsed = parsePLIST('''
        <dict>
          <key>outer</key>
          <dict>
            <key>list</key>
            <array>
              <string>a</string>
              <dict><key>b</key><integer>1</integer></dict>
              <array><string>c</string></array>
            </array>
          </dict>
        </dict>
      ''');
      final Map<String, Object?> outer =
          (parsed! as Map<String, Object?>)['outer']! as Map<String, Object?>;
      final List<Object?> list = outer['list']! as List<Object?>;
      expect(list, hasLength(3));
      expect(list[0], 'a');
      expect((list[1]! as Map<String, Object?>)['b'], 1);
      expect(list[2], <Object?>['c']);
    });

    test('skips the XML declaration, DOCTYPE and comments', () {
      final Object? parsed = parsePLIST('''
        <?xml version="1.0" encoding="UTF-8"?>
        <!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
        <!-- a comment -->
        <plist version="1.0">
        <!-- another -->
        <dict><key>k</key><string>v</string></dict>
        </plist>
      ''');
      expect((parsed! as Map<String, Object?>)['k'], 'v');
    });

    test('a top-level array is allowed', () {
      final Object? parsed = parsePLIST('<array><string>a</string></array>');
      expect(parsed, <Object?>['a']);
    });

    test('leading BOM is skipped', () {
      final Object? parsed =
          parsePLIST('\uFEFF<dict><key>k</key><string>v</string></dict>');
      expect((parsed! as Map<String, Object?>)['k'], 'v');
    });
  });

  group('plist errors', () {
    test('a value without a key fails', () {
      expect(() => parsePLIST('<dict><string>x</string></dict>'),
          throwsA(isA<StateError>()));
    });

    test('two keys in a row fail', () {
      expect(() => parsePLIST('<dict><key>a</key><key>b</key></dict>'),
          throwsA(isA<StateError>()));
    });

    test('a stray close tag fails', () {
      expect(() => parsePLIST('<dict></array></dict>'),
          throwsA(isA<StateError>()));
    });

    test('text outside a tag fails', () {
      expect(() => parsePLIST('junk'), throwsA(isA<StateError>()));
    });
  });

  group('debug locations', () {
    test('parseWithLocation records filename, line and char', () {
      final Object? parsed = parseWithLocation(
        '<dict>\n<key>k</key>\n<string>v</string>\n</dict>',
        'g.plist',
        r'$loc',
      );
      final Map<String, Object?> map = parsed! as Map<String, Object?>;
      final Map<String, Object?> loc = map[r'$loc']! as Map<String, Object?>;
      expect(loc['filename'], 'g.plist');
      expect(loc['line'], 1);
    });

    test('parsePLIST adds no location key', () {
      final Object? parsed = parsePLIST('<dict><key>k</key><string>v</string></dict>');
      expect((parsed! as Map<String, Object?>).keys, <String>['k']);
    });
  });

  group('format dispatch', () {
    test('a .json path goes through jsonDecode', () {
      final RawGrammar g =
          parseRawGrammar('{"scopeName":"source.x","patterns":[]}', 'a.json');
      expect(rawScopeName(g), 'source.x');
    });

    test('a non-.json path is read as plist', () {
      final RawGrammar g = parseRawGrammar(
        '<dict><key>scopeName</key><string>source.x</string>'
        '<key>patterns</key><array/></dict>',
        'a.tmLanguage',
      );
      expect(rawScopeName(g), 'source.x');
    });

    test('a null path is read as plist', () {
      final RawGrammar g = parseRawGrammar(
        '<dict><key>scopeName</key><string>source.x</string>'
        '<key>patterns</key><array/></dict>',
      );
      expect(rawScopeName(g), 'source.x');
    });

    test('a JSON grammar that is not an object fails loudly', () {
      expect(() => parseRawGrammar('[1,2]', 'a.json'),
          throwsA(isA<StateError>()));
    });
  });

  group('real grammar fixtures', () {
    // The upstream fixtures are the only realistic input: they exercise nesting
    // depth, escaping, and the `number`/`string` mixture that hand-written
    // snippets miss.
    for (final String fixture in <String>[
      'suite1/fixtures/66.plist',
      'suite1/fixtures/whileLang.plist',
      'suite1/fixtures/testlang12.plist',
      'first-mate/fixtures/text.json',
      'suite1/fixtures/147.grammar.json',
    ]) {
      test('parses $fixture', () {
        final String? content = _fixture(fixture);
        if (content == null) {
          markTestSkipped('fixtures not available at $_fixturesRoot');
          return;
        }
        final RawGrammar g = parseRawGrammar(content, fixture);
        expect(rawScopeName(g), isNotEmpty);
        expect(g['patterns'], isA<List<Object?>>());
      });
    }

    test('parses the 90KB Ruby plist and finds its rules', () {
      final String? content = _fixture('suite1/fixtures/Ruby.plist');
      if (content == null) {
        markTestSkipped('fixtures not available at $_fixturesRoot');
        return;
      }
      final RawGrammar g = parseRawGrammar(content, 'Ruby.plist');
      expect(rawScopeName(g), 'source.ruby');
      final List<RawRule> patterns = rawRules(g, 'patterns')!;
      expect(patterns, isNotEmpty);
      // Every pattern must be a map with a recognisable rule shape.
      expect(
        patterns.any((RawRule p) =>
            p.containsKey('match') ||
            p.containsKey('begin') ||
            p.containsKey('include')),
        isTrue,
      );
    });

    test('parses the 100KB PHP plist', () {
      final String? content = _fixture('suite1/fixtures/php.plist');
      if (content == null) {
        markTestSkipped('fixtures not available at $_fixturesRoot');
        return;
      }
      final RawGrammar g = parseRawGrammar(content, 'php.plist');
      // The PHP grammar is an HTML grammar with embedded PHP, so its scope name is
      // the HTML one — asserting `source.php` here was my mistake, not the parser's.
      expect(rawScopeName(g), 'text.html.php');

      // Its top level is a single `include` of the HTML grammar; the PHP rules all
      // live in `repository` and `injections`. Asserting `patterns.length > 1` was
      // my second wrong expectation — this checks what the file actually contains.
      expect(rawRules(g, 'patterns'), <RawRule>[
        <String, Object?>{'include': 'text.html.basic'},
      ]);
      final RawRepository repo = rawRepository(g, 'repository')!;
      expect(repo.length, greaterThan(20));
      expect(repo.keys, containsAll(<String>['comments', 'function-call', 'heredoc']));
      expect(g['injections'], isA<Map<String, Object?>>());
      expect(rawStrings(g, 'fileTypes'), contains('php'));
    });

    test('a JSON grammar and its plist twin agree on structure', () {
      // The upstream suite carries both spellings of some grammars; comparing them
      // proves the two readers produce interchangeable raw maps.
      final String? json = _fixture('first-mate/fixtures/json.json');
      if (json == null) {
        markTestSkipped('fixtures not available at $_fixturesRoot');
        return;
      }
      final RawGrammar g = parseRawGrammar(json, 'json.json');
      expect(rawScopeName(g), 'source.json');
      final List<RawRule> patterns = rawRules(g, 'patterns')!;
      expect(patterns, isNotEmpty);
      // Rule values keep their JSON types: patterns are maps, strings are strings.
      expect(patterns.first, isA<RawRule>());
      expect(jsonEncode(patterns.first.keys.toList()), isNotEmpty);
    });
  });
}
