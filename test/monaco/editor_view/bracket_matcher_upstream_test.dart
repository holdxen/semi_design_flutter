// Upstream-semantics tests for the bracket matcher helpers used by
// `contrib/bracketMatching` (`bracketMatching.ts`)
//
//  * `findEnclosingBrackets` mirrors `BracketPairs.findEnclosingBrackets`
//    (issue #1772 / issue #43371 cases in the upstream test file);
//  * `findNextBracket` mirrors `BracketPairs.findNextBracket` used by the
//    jump/select fallbacks;
//  * `matchingBracketsForHighlight` mirrors `BracketMatchingController.
//    _recomputeBrackets`: `never` highlights nothing, `near` only when the
//    cursor is next to a bracket, `always` falls back to the enclosing pair.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart'
    show MonacoMatchBrackets;
import 'package:semi_design_flutter/src/monaco/editor_view/bracket_matcher.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

Map<String, int> _pair(({Position open, Position close})? pair) => pair == null
    ? <String, int>{}
    : <String, int>{
        'openLine': pair.open.lineNumber,
        'openColumn': pair.open.column,
        'closeLine': pair.close.lineNumber,
        'closeColumn': pair.close.column,
      };

void main() {
  group('findEnclosingBrackets (upstream findEnclosingBrackets)', () {
    test('cursor inside a single-line pair returns that pair', () {
      final Document document = Document.create('{  }   {   }   { }');
      expect(
        _pair(findEnclosingBrackets(document, const Position(1, 3))),
        <String, int>{
          'openLine': 1,
          'openColumn': 1,
          'closeLine': 1,
          'closeColumn': 4,
        },
      );
    });

    test('multi-line object returns the enclosing braces (issue #1772)', () {
      final Document document = Document.create(<String>[
        'const x = {',
        '    something: [0, 1, 2],',
        '    another: true,',
        '    somethingmore: [0, 2, 4]',
        '};',
      ].join('\n'));
      expect(
        _pair(findEnclosingBrackets(document, const Position(3, 5))),
        <String, int>{
          'openLine': 1,
          'openColumn': 11,
          'closeLine': 5,
          'closeColumn': 1,
        },
      );
    });

    test('innermost pair wins for nested brackets', () {
      final Document document = Document.create('((1))');
      expect(
        _pair(findEnclosingBrackets(document, const Position(1, 3))),
        <String, int>{
          'openLine': 1,
          'openColumn': 2,
          'closeLine': 1,
          'closeColumn': 4,
        },
      );
    });

    test('no enclosing pair outside brackets', () {
      final Document document = Document.create('1 + 2');
      expect(
        findEnclosingBrackets(document, const Position(1, 3)),
        isNull,
      );
    });

    test('an unclosed pair does not enclose the cursor', () {
      final Document document = Document.create('{ 1');
      expect(
        findEnclosingBrackets(document, const Position(1, 3)),
        isNull,
      );
    });
  });

  group('findNextBracket (upstream findNextBracket)', () {
    const String text = 'var x = (3 + (5-7)); y();';

    test('returns the next bracket position', () {
      final Document document = Document.create(text);
      expect(
        findNextBracket(document, const Position(1, 21)),
        const Position(1, 23),
      );
    });

    test('returns the bracket itself when the cursor is on one', () {
      final Document document = Document.create(text);
      expect(
        findNextBracket(document, const Position(1, 23)),
        const Position(1, 23),
      );
    });

    test('returns null when no bracket follows', () {
      final Document document = Document.create(text);
      expect(findNextBracket(document, const Position(1, 26)), isNull);
    });
  });

  group('matchingBracketsForHighlight (matchBrackets option)', () {
    const String text = 'var x = (3 + (5-7));';
    final Document document = Document.create(text);

    test('never highlights nothing', () {
      expect(
        matchingBracketsForHighlight(
          document,
          const Position(1, 14),
          MonacoMatchBrackets.never,
        ),
        isNull,
      );
    });

    test('near highlights only the adjacent bracket', () {
      expect(
        matchingBracketsForHighlight(
          document,
          const Position(1, 14),
          MonacoMatchBrackets.near,
        ),
        isNotNull,
      );
      expect(
        matchingBracketsForHighlight(
          document,
          const Position(1, 16),
          MonacoMatchBrackets.near,
        ),
        isNull,
      );
    });

    test('always falls back to the enclosing pair', () {
      final ({Position open, Position close})? pair =
          matchingBracketsForHighlight(
        document,
        const Position(1, 16),
        MonacoMatchBrackets.always,
      );
      expect(
        _pair(pair),
        <String, int>{
          'openLine': 1,
          'openColumn': 14,
          'closeLine': 1,
          'closeColumn': 18,
        },
      );
    });

    test('always keeps the adjacent match when there is one', () {
      expect(
        _pair(matchingBracketsForHighlight(
          document,
          const Position(1, 14),
          MonacoMatchBrackets.always,
        )),
        <String, int>{
          'openLine': 1,
          'openColumn': 14,
          'closeLine': 1,
          'closeColumn': 18,
        },
      );
    });
  });
}
