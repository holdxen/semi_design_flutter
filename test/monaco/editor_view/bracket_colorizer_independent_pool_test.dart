// Tests for `BracketColorizer.independentColorPoolPerBracketType`
// (`editor.bracketPairColorization.independentColorPoolPerBracketType`).
//
// Upstream oracle:
//  * `src/vs/editor/common/model/bracketPairsTextModelPart/bracketPairsTree/bracketPairsTree.ts:345-414`
//    (`collectBrackets`: `levelPerBracketType` Map restored after children;
//    `Bracket` pushes `nestingLevelOfEqualBracketType - 1`, 0-based per type).
//  * `src/vs/editor/common/model/bracketPairsTextModelPart/colorizedBracketPairsDecorationProvider.ts:88-124`
//    (`independentColorPoolPerBracketType ? nestingLevelOfEqualBracketType : nestingLevel`,
//    CSS class `bracket-highlighting-${level % 30}` themed by `colorValues[level % colorValues.length]`).
import 'package:flutter/material.dart' show MaterialApp, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/editor_options.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/bracket_pair_colorizer.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart'
    show MonacoEditorView;
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/syntax_highlighter.dart';

String Function(int) _reader(List<String> lines) =>
    (int n) => lines[n - 1];

BracketColorizer _independentPoolColorizer() =>
    BracketColorizer()..independentColorPoolPerBracketType = true;

Map<int, int> _wholeDocColors(BracketColorizer colorizer, List<String> lines) {
  final Map<int, int> all = <int, int>{};
  for (int line = 1; line <= lines.length; line++) {
    final Map<int, int> row = colorizer.colorsFor(
      line,
      _reader(lines),
      totalLines: lines.length,
    );
    row.forEach((int col, int slot) {
      all[(line * 1000) + col] = slot;
    });
  }
  return all;
}

int? _colorAtOffset(List<SyntaxSpan> spans, int offset) {
  for (final SyntaxSpan span in spans) {
    if (offset >= span.start && offset < span.end) return span.foreground;
  }
  return null;
}

void main() {
  group('independentColorPoolPerBracketType = false (default, unchanged)', () {
    test('defaults to false and setter round-trips', () {
      expect(BracketColorizer().independentColorPoolPerBracketType, isFalse);
      final BracketColorizer c = BracketColorizer()
        ..independentColorPoolPerBracketType = true;
      expect(c.independentColorPoolPerBracketType, isTrue);
      c.independentColorPoolPerBracketType = false;
      expect(c.independentColorPoolPerBracketType, isFalse);
    });

    test(
      'classic f({[()]}) depth slots and matched close colors unchanged',
      () {
        final BracketColorizer c = BracketColorizer();
        final Map<int, int> colors = c.colorsFor(
          1,
          _reader(<String>['f({[()]})']),
          totalLines: 1,
        );
        expect(colors, <int, int>{
          1: 0, // (
          2: 1, // {
          3: 2, // [
          4: 3, // (
          5: 3, // )
          6: 2, // ]
          7: 1, // }
          8: 0, // )
        });
      },
    );

    test('mismatched ([{]}) keeps legacy port stack model bit-for-bit', () {
      final Map<int, int> expected = <int, int>{
        0: 0, // ( depth 0
        1: 1, // [ depth 1
        2: 2, // { depth 2
        3: 3, // ] mismatched top `{`: unpaired close colored at stack.length 3
        4: 2, // } matches top `{` -> pops `{` slot 2 (stack now `(`, `[`)
        5: 2, // ) mismatched top `[` -> unpaired close at stack.length 2
      };
      expect(
        BracketColorizer().colorsFor(
          1,
          _reader(<String>['([{]})']),
          totalLines: 1,
        ),
        expected,
      );
      expect(
        (BracketColorizer()..independentColorPoolPerBracketType = false)
            .colorsFor(1, _reader(<String>['([{]})']), totalLines: 1),
        expected,
      );
    });

    test('cross-line nesting and close-bracket-same-color-as-open', () {
      final List<String> lines = <String>[
        '(',
        '  [',
        '    {',
        '    }',
        '  ]',
        ')',
      ];
      final BracketColorizer c = BracketColorizer();
      for (int line = 1; line <= lines.length; line++) {
        final Map<int, int> colors = c.colorsFor(
          line,
          _reader(lines),
          totalLines: lines.length,
        );
        final int offset = lines[line - 1].indexOf(RegExp(r'[()\[\]{}]'));
        final int expected = line <= 3
            ? line - 1
            : 6 - line; // 0,1,2 on open; 2,1,0 on close
        expect(colors[offset], expected, reason: 'line $line');
      }
    });
  });

  group('independentColorPoolPerBracketType = true (independent pools)', () {
    test('([{ all get slot 0 (first of each type) instead of 0,1,2', () {
      final BracketColorizer independent = _independentPoolColorizer();
      expect(
        independent.colorsFor(1, _reader(<String>['([{']), totalLines: 1),
        <int, int>{0: 0, 1: 0, 2: 0},
      );
      expect(
        BracketColorizer().colorsFor(
          1,
          _reader(<String>['([{']),
          totalLines: 1,
        ),
        <int, int>{0: 0, 1: 1, 2: 2},
      );
    });

    test('( [ ( ] and ( ( [ ( sequences track per-type counts', () {
      final BracketColorizer c = _independentPoolColorizer();
      // '( [ ( ]' -> ( slot 0, [ slot 0, ( slot 1; `]` finds top `(` so is
      // unpaired (does not pop `[`) and gets current `[` type count 1.
      expect(
        c.colorsFor(1, _reader(<String>['( [ ( ]']), totalLines: 1),
        <int, int>{0: 0, 2: 0, 4: 1, 6: 1},
      );
      // '( ( [ (' -> ( 0, ( 1, [ 0, ( 2.
      final BracketColorizer c2 = _independentPoolColorizer();
      expect(
        c2.colorsFor(1, _reader(<String>['( ( [ (']), totalLines: 1),
        <int, int>{0: 0, 2: 1, 4: 0, 6: 2},
      );
    });

    test('sibling pairs at same type level share slot 0; same-type child is 1', () {
      final BracketColorizer c = _independentPoolColorizer();
      // Two sibling `[]` pairs inside `(` are both `[` level 0, while the inner
      // `(` inside `(` is `(` level 1.
      expect(
        c.colorsFor(1, _reader(<String>['([]([]))']), totalLines: 1),
        <int, int>{0: 0, 1: 0, 2: 0, 3: 1, 4: 0, 5: 0, 6: 1, 7: 0},
      );
      final BracketColorizer siblings = _independentPoolColorizer();
      expect(
        siblings.colorsFor(
          1,
          _reader(<String>['() () [] [] {} {}']),
          totalLines: 1,
        ),
        <int, int>{
          0: 0, 1: 0, 3: 0, 4: 0, 6: 0, 7: 0, 9: 0, 10: 0, 12: 0, 13: 0, //
          15: 0, 16: 0,
        },
      );
    });

    test('close brackets reuse matched open slot in mixed ({[({[]})]})', () {
      const String text = '({[({[]})]})';
      final BracketColorizer c = _independentPoolColorizer();
      final Map<int, int> colors = c.colorsFor(
        1,
        _reader(<String>[text]),
        totalLines: 1,
      );
      expect(colors, <int, int>{
        0: 0, 1: 0, 2: 0, // outer ( { [ all level 0 of their type
        3: 1, 4: 1, 5: 1, // inner ( { [ all level 1 of their type
        6: 1, 7: 1, 8: 1, // inner ] } ) close slots match their open
        9: 0, 10: 0, 11: 0, // outer ] } ) close slots match their open
      });
      expect(colors[6], colors[5]); // ] == [
      expect(colors[7], colors[4]); // } == {
      expect(colors[8], colors[3]); // ) == (
      expect(colors[9], colors[2]); // ] == [
      expect(colors[10], colors[1]); // } == {
      expect(colors[11], colors[0]); // ) == (
    });

    test('mismatched close keeps port stack model consistent with flag on', () {
      final BracketColorizer c = _independentPoolColorizer();
      // `(` and `[` each start at type-level 0. `)` is mismatched (top is `[`),
      // so it does NOT pop `[` and uses current `(` type count (1); then `]` pops `[`.
      expect(
        c.colorsFor(1, _reader(<String>['([)]']), totalLines: 1),
        <int, int>{0: 0, 1: 0, 2: 1, 3: 0},
      );
    });

    test(
      'upstream getBracketPairsInRange.test.ts `getBracketsInRange` oracle',
      () {
        // Ported from upstream:
        // src/vs/editor/test/common/model/bracketPairColorizer/getBracketPairsInRange.test.ts:283-362
        // AnnotatedDocument(`¹ { [ ( [ [ (  ) ] ] ) ] } { } ²`) strips `¹`/`²` markers;
        // doc.range(1, 2) covers the whole line below.
        const String text = ' { [ ( [ [ (  ) ] ] ) ] } { } ';
        // (0-based char offset, upstream range, nestingLevel, levelEqualBracketType)
        const List<(int, String, int, int)> expected =
            <(int, String, int, int)>[
              (1, '[1,2 -> 1,3]', 0, 0),
              (3, '[1,4 -> 1,5]', 1, 0),
              (5, '[1,6 -> 1,7]', 2, 0),
              (7, '[1,8 -> 1,9]', 3, 1),
              (9, '[1,10 -> 1,11]', 4, 2),
              (11, '[1,12 -> 1,13]', 5, 1),
              (14, '[1,15 -> 1,16]', 5, 1),
              (16, '[1,17 -> 1,18]', 4, 2),
              (18, '[1,19 -> 1,20]', 3, 1),
              (20, '[1,21 -> 1,22]', 2, 0),
              (22, '[1,23 -> 1,24]', 1, 0),
              (24, '[1,25 -> 1,26]', 0, 0),
              (26, '[1,27 -> 1,28]', 0, 0),
              (28, '[1,29 -> 1,30]', 0, 0),
            ];
        final BracketColorizer depth = BracketColorizer();
        final BracketColorizer independent = _independentPoolColorizer();
        final Map<int, int> depthColors = depth.colorsFor(
          1,
          _reader(<String>[text]),
          totalLines: 1,
        );
        final Map<int, int> independentColors = independent.colorsFor(
          1,
          _reader(<String>[text]),
          totalLines: 1,
        );

        // Verify range strings and bracket characters line up with doc offsets.
        for (final (int offset, String range, int level, int eqLevel)
            in expected) {
          final int startCol = int.parse(
            RegExp(r'^\[1,(\d+)').firstMatch(range)!.group(1)!,
          );
          final int endCol = int.parse(
            RegExp(r'-> 1,(\d+)\]$').firstMatch(range)!.group(1)!,
          );
          expect(startCol - 1, offset, reason: 'start of $range');
          expect(endCol - 1, offset + 1, reason: 'end of $range');
          expect(text[offset], isIn('()[]{}'));
          // Upstream `nestingLevel` (0-based for well-matched brackets) is depth slot.
          expect(depthColors[offset], level, reason: 'nestingLevel at $range');
          // Upstream `nestingLevelOfEqualBracketType` (0-based) is independent slot.
          expect(
            independentColors[offset],
            eqLevel,
            reason: 'levelEqualBracketType at $range',
          );
        }
        expect(independentColors.length, expected.length);
        expect(depthColors.length, expected.length);
      },
    );

    test('per-type pools accumulate across lines and restore on close', () {
      final List<String> lines = <String>[
        '(', // `(` level 0 -> slot 0
        '  [ (', // `[` first of type -> 0, inner `(` second of type -> 1
        '  ) ]', // `)` closes inner `(` -> 1, `]` closes `[` -> 0
        '  { [', // `[` pool restored -> 0 again; `{` also first of type -> 0
        ']}', // `]` closes top `[` -> 0, `}` closes `{` -> 0
        ')', // closes line 1 `(` -> 0
      ];
      final BracketColorizer c = _independentPoolColorizer();
      final String Function(int) read = _reader(lines);
      expect(c.colorsFor(1, read, totalLines: lines.length), <int, int>{0: 0});
      expect(c.colorsFor(2, read, totalLines: lines.length), <int, int>{
        2: 0,
        4: 1,
      });
      expect(c.colorsFor(3, read, totalLines: lines.length), <int, int>{
        2: 1,
        4: 0,
      });
      expect(c.colorsFor(4, read, totalLines: lines.length), <int, int>{
        2: 0,
        4: 0,
      });
      expect(c.colorsFor(5, read, totalLines: lines.length), <int, int>{
        0: 0,
        1: 0,
      });
      expect(c.colorsFor(6, read, totalLines: lines.length), <int, int>{0: 0});
    });
  });

  group('live flag toggle and incremental cache consistency', () {
    test('flipping flag on same instance invalidates cached colors', () {
      final List<String> lines = <String>['([{', '([{'];
      final BracketColorizer c = BracketColorizer();
      final Map<int, int> before1 = Map<int, int>.of(
        c.colorsFor(1, _reader(lines), totalLines: 2),
      );
      expect(before1, <int, int>{0: 0, 1: 1, 2: 2});

      c.independentColorPoolPerBracketType = true;
      expect(c.independentColorPoolPerBracketType, isTrue);
      // No manual invalidateAll() — setter must invalidate caches itself.
      // Line 2 sits inside line 1's unclosed `(`/`[`/`{`, so each line 2 open is
      // the SECOND open of its own type (slot 1) and depth slot 3/4/5 in depth mode.
      expect(c.colorsFor(1, _reader(lines), totalLines: 2), <int, int>{
        0: 0,
        1: 0,
        2: 0,
      });
      expect(c.colorsFor(2, _reader(lines), totalLines: 2), <int, int>{
        0: 1,
        1: 1,
        2: 1,
      });

      c.independentColorPoolPerBracketType = false;
      expect(c.colorsFor(1, _reader(lines), totalLines: 2), before1);
      expect(c.colorsFor(2, _reader(lines), totalLines: 2), <int, int>{
        0: 3,
        1: 4,
        2: 5,
      });
    });

    test('setting same flag value preserves cache semantics', () {
      final BracketColorizer c = _independentPoolColorizer();
      final List<String> lines = <String>['([{'];
      expect(c.colorsFor(1, _reader(lines), totalLines: 1), <int, int>{
        0: 0,
        1: 0,
        2: 0,
      });
      c.independentColorPoolPerBracketType = true;
      expect(c.colorsFor(1, _reader(lines), totalLines: 1), <int, int>{
        0: 0,
        1: 0,
        2: 0,
      });
    });

    test('invalidateFrom + _sameStack shortcut match fresh colorizer (flag on)', () {
      final List<String> lines = <String>[
        'foo(bar, [baz]) {',
        '  ((',
        '  ))',
        '}',
        '([',
      ];
      final BracketColorizer incremental = _independentPoolColorizer();
      for (int line = 1; line <= lines.length; line++) {
        incremental.colorsFor(line, _reader(lines), totalLines: lines.length);
      }

      // Edit line 2 by wrapping in `[...]` then back to different brackets whose
      // net end stack is identical (`((` -> `[[]` has different stack chars;
      // `( (` -> `[[` changes stack; `((` -> `({` changes type counts). Use
      // `((` -> `( (` (same stack, same slots) and then `([` (same depth, diff type).
      lines[1] = '([(';
      incremental.invalidateFrom(2);
      Map<int, int> expected = _wholeDocColors(
        _independentPoolColorizer(),
        lines,
      );
      expect(_wholeDocColors(incremental, lines), expected);

      // Replace line 2 `([(` with `(` (end stack shrinks -> downstream recomputes).
      lines[1] = '(';
      incremental.invalidateFrom(2);
      expected = _wholeDocColors(_independentPoolColorizer(), lines);
      expect(_wholeDocColors(incremental, lines), expected);

      // Same-type-preserving edit on line 4 (`}` -> `{` then `}`) where net end
      // stack after the edit is unchanged vs pre-invalidation cache -> early exit
      // at `_sameStack` must still leave subsequent cached lines correct.
      incremental.colorsFor(5, _reader(lines), totalLines: lines.length);
      incremental.invalidateFrom(4);
      lines[3] = ' { } ';
      incremental.invalidateFrom(4);
      expected = _wholeDocColors(_independentPoolColorizer(), lines);
      expect(_wholeDocColors(incremental, lines), expected);

      // truncateTo + edit + invalidateFrom also matches fresh instance.
      lines.removeRange(2, lines.length);
      incremental.truncateTo(lines.length);
      lines[0] = '(([';
      incremental.invalidateFrom(1);
      expected = _wholeDocColors(_independentPoolColorizer(), lines);
      expect(_wholeDocColors(incremental, lines), expected);
    });
  });

  group('applyBracketColors with independent pool slots and palette modulo', () {
    test('slots map onto palette by modulo like upstream colorValues[level % len]', () {
      final List<int> palette3 = <int>[0xFF111111, 0xFF222222, 0xFF333333];
      // Build 35 nested same-type `(` opens + 35 closes -> slots 0..34 on opens.
      final String openRun = '(' * 35;
      final BracketColorizer c = _independentPoolColorizer();
      final Map<int, int> colors = c.colorsFor(
        1,
        _reader(<String>[openRun]),
        totalLines: 1,
      );
      for (int slot = 0; slot < 35; slot++) {
        expect(colors[slot], slot);
      }

      final List<SyntaxSpan> spans = applyBracketColors(
        const <SyntaxSpan>[],
        openRun.length,
        colors,
        palette3,
        0xFFFFFFFF,
      );
      for (int i = 0; i < 35; i++) {
        final int fg = _colorAtOffset(spans, i)!;
        // Port maps slot % palette.length; upstream maps (level % 30) % palette.length.
        // 30 is a multiple of 3 (and of 6), so both formulas are identical for 3 & 6.
        final int upstreamColor = palette3[(i % 30) % palette3.length];
        expect(fg, palette3[i % 3], reason: 'slot $i mod palette length 3');
        expect(fg, upstreamColor, reason: 'upstream parity at slot $i');
      }

      // Default 6-color palettes also satisfy `(level % 30) % 6 == level % 6`.
      for (int level = 0; level < 35; level++) {
        expect(
          level % kBracketPaletteDark.length,
          (level % 30) % kBracketPaletteDark.length,
        );
      }
    });

    test(
      'non-bracket text keeps syntax foregrounds when pool slots are sparse',
      () {
        const SyntaxSpan baseSpan = SyntaxSpan(
          start: 0,
          end: 5,
          foreground: 0xFFABCDEF,
        );
        final List<SyntaxSpan> spans = applyBracketColors(
          <SyntaxSpan>[baseSpan],
          5,
          <int, int>{0: 0, 4: 1},
          <int>[0xFFFF0000, 0xFF00FF00, 0xFF0000FF],
          0xFF000000,
        );
        expect(_colorAtOffset(spans, 0), 0xFFFF0000);
        expect(_colorAtOffset(spans, 2), 0xFFABCDEF);
        expect(_colorAtOffset(spans, 4), 0xFF00FF00);
      },
    );
  });

  // NOTE FOR LEAD: this widget test exercises `SemiCodeEditor` end-to-end and
  // REQUIRES applying the reported `_syncBracketColorizer` hunk in
  // `semi_code_editor.dart` (and the `SemiCodeView` hunk is unrelated to this test).
  group('SemiCodeEditor integration (requires _syncBracketColorizer hunk)', () {
    testWidgets('independentColorPoolPerBracketType reaches BracketColorizer', (
      WidgetTester tester,
    ) async {
      Future<MonacoEditorView> pumpWith(bool independent) async {
        await tester.pumpWidget(
          MaterialApp(
            home: SizedBox(
              width: 600,
              height: 300,
              child: SemiCodeEditor(
                text: '([{',
                options: MonacoEditorOptions(
                  bracketPairColorization: true,
                  independentColorPoolPerBracketType: independent,
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        final Iterable<MonacoEditorView> views = tester
            .widgetList<MonacoEditorView>(find.byType(MonacoEditorView))
            .where((MonacoEditorView v) => v.bracketColorizer != null);
        expect(views, isNotEmpty);
        return views.first;
      }

      MonacoEditorView view = await pumpWith(true);
      BracketColorizer colorizer = view.bracketColorizer!;
      expect(colorizer.independentColorPoolPerBracketType, isTrue);
      Map<int, int> colors = colorizer.colorsFor(
        1,
        (_) => '([{',
        totalLines: 1,
      );
      expect(colors, <int, int>{0: 0, 1: 0, 2: 0});
      List<SyntaxSpan> spans = applyBracketColors(
        const <SyntaxSpan>[],
        3,
        colors,
        view.bracketColorPalette,
        0xFF000000,
      );
      for (int i = 0; i < 3; i++) {
        expect(_colorAtOffset(spans, i), view.bracketColorPalette[0]);
      }

      // Live widget option toggle (false) flows through didUpdateWidget →
      // `_syncBracketColorizer()` → setter invalidation.
      view = await pumpWith(false);
      colorizer = view.bracketColorizer!;
      expect(colorizer.independentColorPoolPerBracketType, isFalse);
      colors = colorizer.colorsFor(1, (_) => '([{', totalLines: 1);
      expect(colors, <int, int>{0: 0, 1: 1, 2: 2});
    });
  });
}
