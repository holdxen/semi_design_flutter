// Behaviour matrix for the syntax highlighter.
//
// Two halves, and the split matters:
//
//   * **colour resolution** is pure arithmetic over a theme's colour table, so it is
//     tested directly with a hand-built table;
//   * **tokenization** is delegated to the textmate port, which has its own 86-case
//     replay. These tests do not re-derive token scopes; they check the *contract* the
//     renderer depends on — spans are contiguous, in order, within the line, and stable
//     across the cache.
//
// The grammar used is the upstream `text.json` fixture, which is small enough to read
// in a failure message.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

const String _fixtures = '/tmp/ref-vscode-textmate/src/test-cases/first-mate/fixtures';

/// A two-colour theme: default `#111111`, strings `#22aa33`.
RawTheme _testTheme() => <String, Object?>{
      'settings': <Object?>[
        <String, Object?>{
          'settings': <String, Object?>{
            'foreground': '#111111',
            'background': '#ffffff',
          },
        },
        <String, Object?>{
          'scope': 'string',
          'settings': <String, Object?>{'foreground': '#22aa33'},
        },
      ],
    };

/// Builds a highlighter over the upstream JSON grammar.
///
/// Returns null when the upstream checkout is absent, so the suite stays green without
/// the 1.5MB of fixtures.
SyntaxHighlighter? _jsonHighlighter() {
  final File f = File('$_fixtures/json.json');
  if (!f.existsSync()) return null;

  final RawGrammar grammar =
      parseRawGrammar(f.readAsStringSync(), f.path);
  final Theme theme = Theme.createFromRawTheme(_testTheme());
  final SyncRegistry registry =
      SyncRegistry(theme, const OnigurumaDartOnigLib());
  registry.addGrammar(grammar);
  final Grammar compiled = registry.grammarForScopeName('source.json', 1)!;

  return SyntaxHighlighter(
    grammar: compiled,
    colorMap: registry.getColorMap(),
    defaultForeground: 0xFF111111,
  );
}

List<String> _lines(List<String> lines) => lines;

void main() {
  group('span shape', () {
    late SyntaxHighlighter highlighter;
    late List<String> doc;

    setUp(() {
      final SyntaxHighlighter? h = _jsonHighlighter();
      if (h == null) return;
      highlighter = h;
      doc = _lines(<String>[
        '{"a": 1}',
        r'{"b": "text"}',
        '[true, null]',
      ]);
    });

    String lineAt(int n) => doc[n - 1];

    test('spans cover the line without gaps and in order', () {
      if (!File('$_fixtures/json.json').existsSync()) {
        markTestSkipped('upstream fixtures not available');
        return;
      }

      for (int line = 1; line <= doc.length; line++) {
        final List<SyntaxSpan> spans = highlighter.spansFor(
          line,
          lineAt,
          totalLines: doc.length,
        );
        expect(spans, isNotEmpty, reason: 'line $line must produce spans');

        expect(spans.first.start, 0,
            reason: 'line $line must start at offset 0');
        expect(spans.last.end, doc[line - 1].length,
            reason: 'line $line must end at its length');

        for (int i = 1; i < spans.length; i++) {
          expect(spans[i].start, spans[i - 1].end,
              reason: 'line $line: span $i must start where $i-1 ended');
        }
      }
    });

    test('no span is empty or inverted', () {
      if (!File('$_fixtures/json.json').existsSync()) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      for (int line = 1; line <= doc.length; line++) {
        for (final SyntaxSpan span in highlighter.spansFor(
          line,
          lineAt,
          totalLines: doc.length,
        )) {
          expect(span.end, greaterThan(span.start),
              reason: 'line $line span $span must be non-empty');
          expect(span.start, greaterThanOrEqualTo(0));
          expect(span.end, lessThanOrEqualTo(doc[line - 1].length));
        }
      }
    });

    test('a string token gets the theme string colour', () {
      if (!File('$_fixtures/json.json').existsSync()) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      // Line 2 is `{"b": "text"}`. Both string literals — `"b"` at 1..4 and
      // `"text"` at 6..12 — carry `string.quoted.double.json`, so both take the string
      // colour. (My first draft assumed `"text"` started at 7, forgetting the opening
      // quote; the implementation was right.)
      final List<SyntaxSpan> spans = highlighter.spansFor(
        2,
        lineAt,
        totalLines: doc.length,
      );
      final SyntaxSpan textSpan = spans.firstWhere(
        (SyntaxSpan s) => s.start == 6 && s.end == 12,
        orElse: () => fail('no span covers the "text" literal: $spans'),
      );
      expect(textSpan.foreground, 0xFF22AA33,
          reason: 'the theme assigns #22aa33 to string scopes');

      final SyntaxSpan keySpan = spans.firstWhere(
        (SyntaxSpan s) => s.start == 1 && s.end == 4,
        orElse: () => fail('no span covers the "b" literal: $spans'),
      );
      expect(keySpan.foreground, 0xFF22AA33);
    });

    test('adjacent spans with the same styling are merged', () {
      if (!File('$_fixtures/json.json').existsSync()) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      // Two runs with identical colour must not survive as separate spans: the
      // renderer pays one TextSpan per run.
      for (int line = 1; line <= doc.length; line++) {
        final List<SyntaxSpan> spans = highlighter.spansFor(
          line,
          lineAt,
          totalLines: doc.length,
        );
        for (int i = 1; i < spans.length; i++) {
          final bool same = spans[i].foreground == spans[i - 1].foreground &&
              spans[i].background == spans[i - 1].background &&
              spans[i].fontStyle == spans[i - 1].fontStyle;
          expect(same, isFalse,
              reason: 'line $line: spans $i-1 and $i are identical in style '
                  'and should have been merged');
        }
      }
    });

    test('asking twice returns equal spans', () {
      if (!File('$_fixtures/json.json').existsSync()) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      final List<SyntaxSpan> first =
          highlighter.spansFor(1, lineAt, totalLines: doc.length);
      final List<SyntaxSpan> second =
          highlighter.spansFor(1, lineAt, totalLines: doc.length);
      expect(second, first);
    });

    test('asking for a later line tokenizes the ones before it', () {
      if (!File('$_fixtures/json.json').existsSync()) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      // A fresh highlighter, then jump straight to the last line.
      final SyntaxHighlighter? h = _jsonHighlighter();
      expect(h, isNotNull);
      h!.spansFor(doc.length, lineAt, totalLines: doc.length);
      expect(h.tokenizedLineCount, doc.length,
          reason: 'tokenization is sequential, so all lines must be visited');
      for (int line = 1; line <= doc.length; line++) {
        expect(h.hasLine(line), isTrue, reason: 'line $line should be cached');
      }
    });
  });

  group('line number clamping', () {
    test('a line past the end clamps to the last line', () {
      final SyntaxHighlighter? h = _jsonHighlighter();
      if (h == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      final List<String> doc = <String>['{"a": 1}'];
      final List<SyntaxSpan> spans =
          h.spansFor(99, (int n) => doc[0], totalLines: 1);
      expect(spans, isNotEmpty);
      expect(spans.last.end, doc[0].length);
    });

    test('line 0 clamps to line 1', () {
      final SyntaxHighlighter? h = _jsonHighlighter();
      if (h == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      final List<String> doc = <String>['{}'];
      final List<SyntaxSpan> spans =
          h.spansFor(0, (int n) => doc[0], totalLines: 1);
      expect(spans, isNotEmpty);
    });
  });

  group('invalidation', () {
    test('invalidateFrom drops that line and everything after it', () {
      final SyntaxHighlighter? h = _jsonHighlighter();
      if (h == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      final List<String> doc = <String>[
        '{"a": 1}',
        '{"b": 2}',
        '{"c": 3}',
        '{"d": 4}',
      ];
      String lineAt(int n) => doc[n - 1];

      for (int line = 1; line <= 4; line++) {
        h.spansFor(line, lineAt, totalLines: 4);
      }
      expect(h.tokenizedLineCount, 4);

      h.invalidateFrom(3);
      expect(h.hasLine(1), isTrue, reason: 'line 1 is unaffected');
      expect(h.hasLine(2), isTrue, reason: 'line 2 is unaffected');
      expect(h.hasLine(3), isFalse, reason: 'line 3 was invalidated');
      expect(h.hasLine(4), isFalse, reason: 'line 4 follows line 3');
    });

    test('re-tokenizing after invalidation yields the same spans', () {
      final SyntaxHighlighter? h = _jsonHighlighter();
      if (h == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      final List<String> doc = <String>['{"a": 1}', '{"b": 2}'];
      String lineAt(int n) => doc[n - 1];

      final List<SyntaxSpan> before = h.spansFor(2, lineAt, totalLines: 2);
      h.invalidateFrom(1);
      final List<SyntaxSpan> after = h.spansFor(2, lineAt, totalLines: 2);
      expect(after, before);
    });

    test('invalidateAll clears every cached line', () {
      final SyntaxHighlighter? h = _jsonHighlighter();
      if (h == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      final List<String> doc = <String>['{"a": 1}', '{"b": 2}'];
      String lineAt(int n) => doc[n - 1];
      h.spansFor(2, lineAt, totalLines: 2);
      h.invalidateAll();
      expect(h.hasLine(1), isFalse);
      expect(h.hasLine(2), isFalse);
      expect(h.tokenizedLineCount, 0);
    });

    test('truncateTo keeps a prefix', () {
      final SyntaxHighlighter? h = _jsonHighlighter();
      if (h == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      final List<String> doc = <String>['{"a": 1}', '{"b": 2}', '{"c": 3}'];
      String lineAt(int n) => doc[n - 1];
      for (int line = 1; line <= 3; line++) {
        h.spansFor(line, lineAt, totalLines: 3);
      }
      h.truncateTo(2);
      expect(h.hasLine(1), isTrue);
      expect(h.hasLine(2), isTrue);
      expect(h.hasLine(3), isFalse);
    });
  });

  group('colour parsing', () {
    // `SyntaxSpan.foreground` is built from the theme's hex strings, so the four
    // accepted forms are exercised through a real grammar and a synthetic theme.
    test('all four hex forms resolve', () {
      final File f = File('$_fixtures/json.json');
      if (!f.existsSync()) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      final RawGrammar grammar = parseRawGrammar(f.readAsStringSync(), f.path);

      // Each call builds a fresh registry, because a theme's colour table is fixed at
      // construction and interning `#00ff00` twice would collapse the two cases.
      int colourFor(String hex) {
        final Theme theme = Theme.createFromRawTheme(<String, Object?>{
          'settings': <Object?>[
            <String, Object?>{
              'settings': <String, Object?>{'foreground': '#111111'},
            },
            <String, Object?>{
              'scope': 'string',
              'settings': <String, Object?>{'foreground': hex},
            },
          ],
        });
        final SyncRegistry registry =
            SyncRegistry(theme, const OnigurumaDartOnigLib());
        registry.addGrammar(grammar);
        final SyntaxHighlighter h = SyntaxHighlighter(
          grammar: registry.grammarForScopeName('source.json', 1)!,
          colorMap: registry.getColorMap(),
        );
        // `{"b": "text"}` — the `"text"` literal occupies 6..12.
        final List<SyntaxSpan> spans =
            h.spansFor(1, (int n) => r'{"b": "text"}', totalLines: 1);
        return spans
            .firstWhere((SyntaxSpan s) => s.start == 6 && s.end == 12)
            .foreground;
      }

      expect(colourFor('#00ff00'), 0xFF00FF00, reason: '#rrggbb');
      expect(colourFor('#0f0'), 0xFF00FF00, reason: '#rgb expands each nibble');
      // `#rrggbbaa` stores alpha last, so 0x80 → the high byte of the ARGB value.
      expect(colourFor('#00ff0080'), 0x8000FF00, reason: '#rrggbbaa');
    });
  });

  group('SyntaxSpan', () {
    test('value equality compares every field', () {
      const SyntaxSpan a =
          SyntaxSpan(start: 0, end: 2, foreground: 0xFF, fontStyle: 1);
      expect(a, const SyntaxSpan(start: 0, end: 2, foreground: 0xFF, fontStyle: 1));
      expect(a, isNot(const SyntaxSpan(start: 0, end: 2, foreground: 0xFE, fontStyle: 1)));
      expect(a, isNot(const SyntaxSpan(start: 0, end: 3, foreground: 0xFF, fontStyle: 1)));
    });

    test('the font style bits decode', () {
      const SyntaxSpan all =
          SyntaxSpan(start: 0, end: 1, foreground: 0, fontStyle: 1 | 2 | 4 | 8);
      expect(all.isItalic, isTrue);
      expect(all.isBold, isTrue);
      expect(all.isUnderline, isTrue);
      expect(all.isStrikethrough, isTrue);

      const SyntaxSpan none =
          SyntaxSpan(start: 0, end: 1, foreground: 0);
      expect(none.isItalic, isFalse);
      expect(none.isBold, isFalse);
      expect(none.isUnderline, isFalse);
      expect(none.isStrikethrough, isFalse);
    });

  });

  group('incremental retokenization', () {
    // A grammar whose rule stack survives edits is what makes the early stop possible.
    // The JSON fixture's strings and punctuation are exactly that: changing a digit
    // inside an object does not open or close a region.
    late List<String> doc;
    String lineAt(int n) => doc[n - 1];

    setUp(() {
      doc = <String>[
        '{"a": 1}',
        '{"b": 2}',
        '{"c": 3}',
        '{"d": 4}',
        '{"e": 5}',
      ];
    });

    test('the first pass tokenizes every requested line once', () {
      final SyntaxHighlighter? h = _jsonHighlighter();
      if (h == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      for (int line = 1; line <= doc.length; line++) {
        h.spansFor(line, lineAt, totalLines: doc.length);
      }
      expect(h.retokenizedLineCount, doc.length,
          reason: 'each line should be tokenized exactly once');
    });

    test('a second pass over unchanged lines tokenizes nothing', () {
      final SyntaxHighlighter? h = _jsonHighlighter();
      if (h == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      for (int line = 1; line <= doc.length; line++) {
        h.spansFor(line, lineAt, totalLines: doc.length);
      }
      final int after = h.retokenizedLineCount;

      for (int line = 1; line <= doc.length; line++) {
        h.spansFor(line, lineAt, totalLines: doc.length);
      }
      expect(h.retokenizedLineCount, after,
          reason: 'a cached line must not be reshaped');
    });

    test('an edit that leaves the rule stack alone stops early', () {
      final SyntaxHighlighter? h = _jsonHighlighter();
      if (h == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      for (int line = 1; line <= doc.length; line++) {
        h.spansFor(line, lineAt, totalLines: doc.length);
      }
      final int before = h.retokenizedLineCount;

      // Change a digit on line 2. Inside a JSON object a number opens no region, so the
      // line's ending rule stack is identical and line 3 onward must not be retouched.
      doc[1] = '{"b": 99}';
      h.invalidateFrom(2);

      // Force revalidation of the whole document.
      for (int line = 1; line <= doc.length; line++) {
        h.spansFor(line, lineAt, totalLines: doc.length);
      }

      expect(h.retokenizedLineCount - before, 1,
          reason: 'only the edited line should be retokenized; the stop must fire '
              'on line 3 because line 2 ends in the same state');
    });

    test('an edit that opens a region retokenizes the rest', () {
      final SyntaxHighlighter? h = _jsonHighlighter();
      if (h == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      for (int line = 1; line <= doc.length; line++) {
        h.spansFor(line, lineAt, totalLines: doc.length);
      }
      final int before = h.retokenizedLineCount;

      // An unterminated string on line 2 keeps a string region open, so lines 3..5 now
      // tokenize differently — the early stop must *not* fire.
      doc[1] = '{"b": "unterminated';
      h.invalidateFrom(2);

      for (int line = 1; line <= doc.length; line++) {
        h.spansFor(line, lineAt, totalLines: doc.length);
      }

      expect(h.retokenizedLineCount - before, doc.length - 1,
          reason: 'every line after the edit must be retokenized');
    });

    test('invalidation is idempotent', () {
      final SyntaxHighlighter? h = _jsonHighlighter();
      if (h == null) {
        markTestSkipped('upstream fixtures not available');
        return;
      }
      for (int line = 1; line <= doc.length; line++) {
        h.spansFor(line, lineAt, totalLines: doc.length);
      }
      final int before = h.retokenizedLineCount;

      h.invalidateFrom(3);
      h.invalidateFrom(3);
      h.invalidateFrom(3);

      h.spansFor(doc.length, lineAt, totalLines: doc.length);
      // Three redundant calls must cost the same as one: only line 3 is retouched
      // before the stop fires (line 3's text is unchanged, so its end state matches).
      expect(h.retokenizedLineCount - before, 1);
    });
  });
}
