// Upstream-derived tests for the faithful port of VS Code's suggest fuzzy
// scorer (`lib/src/monaco/language/fuzzy_scorer.dart`).
//
// Upstream reference: VS Code `bfbf12b35b9` (1.148.0).
//  * `src/vs/base/common/filters.ts` — `fuzzyScore` (`:698-845`),
//    `fuzzyScoreGraceful` / `fuzzyScoreGracefulAggressive` (`:936-989`),
//    `anyScore` (`:505-515`), `createMatches` (`:518-534`),
//    `FuzzyScore.Default` (`:677`), `FuzzyScoreOptions.default` (`:686`).
//  * `src/vs/editor/contrib/suggest/browser/suggestModel.ts:620-621` —
//    `{ ...FuzzyScoreOptions.default, firstMatchCanBeWeak:
//    !editor.getOption(EditorOption.suggest).matchOnWordStartOnly }`.
//  * `src/vs/editor/contrib/suggest/browser/completionModel.ts:140` —
//    strict `fuzzyScore` vs `fuzzyScoreGracefulAggressive` when
//    `suggest.filterGraceful`; `:203` filterText scoring; `:213` label
//    `anyScore` highlights; `:219` label scoring.
//  * `src/vs/editor/contrib/suggest/browser/suggestInlineCompletions.ts:212` —
//    inline quick suggestion scorer options
//    `{ boostFullMatch: false, firstMatchCanBeWeak: false }`.
//  * `src/vs/base/test/common/filters.test.ts` — upstream test cases
//    ported verbatim below (each cites its `test(...)` name).
//
// The expected highlight decorations come from upstream's own
// `assertMatches` helper (`filters.test.ts:289-302`): matched characters are
// prefixed with `^`. Exact score numbers were captured by executing the
// upstream `filters.ts` scorer with Node (see the report's oracle table) so
// the port is pinned to upstream integers, not to the old approximation.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/fuzzy_match.dart';

/// Port of `assertMatches` from `filters.test.ts:289-302`.
void expectMatches(
  String pattern,
  String word,
  String? decoratedWord,
  FuzzyScorer filter, {
  int patternPos = 0,
  int wordPos = 0,
  bool firstMatchCanBeWeak = false,
  bool boostFullMatch = true,
}) {
  final FuzzyScore? r = filter(
    pattern,
    pattern.toLowerCase(),
    patternPos,
    word,
    word.toLowerCase(),
    wordPos,
    FuzzyScoreOptions(
      firstMatchCanBeWeak: firstMatchCanBeWeak,
      boostFullMatch: boostFullMatch,
    ),
  );
  expect(
    (decoratedWord == null) == (r == null),
    isTrue,
    reason: '$pattern / $word',
  );
  if (r != null) {
    final List<FuzzyMatch> matches = createMatches(r);
    final StringBuffer actual = StringBuffer();
    int pos = 0;
    for (final FuzzyMatch match in matches) {
      actual.write(word.substring(pos, match.start));
      actual.write('^');
      actual.write(word.substring(match.start, match.end).split('').join('^'));
      pos = match.end;
    }
    actual.write(word.substring(pos));
    expect(actual.toString(), decoratedWord);
  }
}

/// Port of `assertTopScore` from `filters.test.ts:505-516`.
void expectTopScore(
  FuzzyScorer filter,
  String pattern,
  int expected,
  List<String> words,
) {
  int topScore = -(100 * 10);
  int topIdx = 0;
  for (int i = 0; i < words.length; i++) {
    final String word = words[i];
    final FuzzyScore? m = filter(
      pattern,
      pattern.toLowerCase(),
      0,
      word,
      word.toLowerCase(),
      0,
    );
    if (m != null && m.score > topScore) {
      topScore = m.score;
      topIdx = i;
    }
  }
  expect(topIdx, expected, reason: '$pattern -> actual=${words[topIdx]}');
}

/// Convenience: upstream `fuzzyScore` with default options at position 0/0.
FuzzyScore? score(String pattern, String word, {bool weak = false}) {
  return fuzzyScore(
    pattern,
    pattern.toLowerCase(),
    0,
    word,
    word.toLowerCase(),
    0,
    FuzzyScoreOptions(firstMatchCanBeWeak: weak, boostFullMatch: true),
  );
}

void main() {
  group('fuzzyScore exact scores (upstream filters.ts oracle)', () {
    test(
      'case-insensitive common prefix, camel-case and separator bonuses',
      () {
        // `foo` vs `fooBar`: common prefix (7+7+7), gap, post-separator word
        // start (5), skipped chars penalty.
        final FuzzyScore fooBar = score('foo', 'fooBar')!;
        expect(fooBar.score, 18);
        expect(fooBar.wordStart, 0);
        expect(fooBar.matches, <int>[2, 1, 0]);
        expect(createMatches(fooBar), const <FuzzyMatch>[FuzzyMatch(0, 3)]);

        // `fb` vs `fooBar`: word-start prefix (7) + camel-case word start (5?),
        // gap penalties. Upstream oracle: score 2 at [0, 3].
        final FuzzyScore fb = score('fb', 'fooBar')!;
        expect(fb.score, 2);
        expect(fb.matches, <int>[3, 0]);
        expect(createMatches(fb), const <FuzzyMatch>[
          FuzzyMatch(0, 1),
          FuzzyMatch(3, 4),
        ]);

        // Same letters mid-word (`fxxbxx`) rank far below the camel-case match.
        expect(score('fb', 'fxxbxx')!.score, -4);

        // Separator word starts: `_` before b.
        expect(score('ab', 'a_b')!.score, 5);
      },
    );

    test('full match boost and case-sensitive prefix bonus', () {
      // `foo` vs `foo`: 7+7+7 + consecutive bonuses + gap/end penalty, then
      // `boostFullMatch` +2.
      expect(score('foo', 'foo')!.score, 20);
      expect(score('foo', 'fooBar')!.score, 18);
      // Case difference loses the common-prefix exact-case bonus (7 -> 5).
      expect(score('F', 'foo')!.score, 0);
      expect(score('F', 'Foo')!.score, 2);
      expect(score('f', 'foo')!.score, 2);
      expect(score('Foo', 'foo')!.score, 18);
      expect(score('Foo', 'Foo')!.score, 20);
      // `boostFullMatch: false` drops the +2 full-match boost.
      final FuzzyScore noBoost = fuzzyScore(
        'foo',
        'foo',
        0,
        'foo',
        'foo',
        0,
        const FuzzyScoreOptions(
          firstMatchCanBeWeak: false,
          boostFullMatch: false,
        ),
      )!;
      expect(noBoost.score, 18);
    });

    test('firstMatchCanBeWeak controls the strong-first-match requirement', () {
      // `a` only matches the last letter of `beta`: rejected strictly,
      // accepted weakly with a negative score.
      expect(score('a', 'beta'), isNull);
      final FuzzyScore weak = score('a', 'beta', weak: true)!;
      expect(weak.score, -12);
      expect(weak.matches, <int>[3]);
      expect(createMatches(weak), const <FuzzyMatch>[FuzzyMatch(3, 4)]);

      // `c` vs `description`: strict null, weak -12 at index 3.
      expect(score('c', 'description'), isNull);
      expect(score('c', 'description', weak: true)!.score, -12);
      expect(score('c', 'Console')!.score, 0);

      // `Three` vs `HTMLHRElement` (#26995-era weak case): the first match
      // `T` is mid-word uppercase, so it is rejected strictly.
      expect(score('Three', 'HTMLHRElement'), isNull);
      final FuzzyScore three = score('Three', 'HTMLHRElement', weak: true)!;
      expect(three.score, -15);
      expect(three.matches, <int>[8, 6, 5, 4, 1]);
      expect(createMatches(three), const <FuzzyMatch>[
        FuzzyMatch(1, 2),
        FuzzyMatch(4, 7),
        FuzzyMatch(8, 9),
      ]);

      // `tor` vs `constructor`: first `t` is inside the word.
      expect(score('tor', 'constructor'), isNull);
      expect(score('tor', 'constructor', weak: true)!.score, -13);
    });

    test('wordStart / patternStart positions (upstream patternPos tests)', () {
      // `filters.test.ts` "patternPos isn't working correctly #79815".
      expect(
        fuzzyScore(
          ':p',
          ':p',
          1,
          'aprop',
          'aprop',
          0,
          const FuzzyScoreOptions(
            firstMatchCanBeWeak: true,
            boostFullMatch: true,
          ),
        )!.score,
        -9,
      );
      expect(
        fuzzyScore(
          ':p',
          ':p',
          1,
          'aprop',
          'aprop',
          0,
          const FuzzyScoreOptions(
            firstMatchCanBeWeak: false,
            boostFullMatch: true,
          ),
        ),
        isNull,
      );
      // wordStart = 1 with patternStart = 1 (`:p` matching `proP` at 1..1).
      final FuzzyScore proP = fuzzyScore(
        ':p',
        ':p',
        1,
        'proP',
        'prop',
        1,
        const FuzzyScoreOptions(
          firstMatchCanBeWeak: false,
          boostFullMatch: true,
        ),
      )!;
      expect(proP.score, -2);
      expect(proP.wordStart, 1);
      expect(createMatches(proP), const <FuzzyMatch>[FuzzyMatch(3, 4)]);

      // `filters.test.ts` '"Go to Symbol" ... #84787': patternStart 1 with
      // weak first match still matches.
      final FuzzyScore get = fuzzyScore(
        ':get',
        ':get',
        1,
        'get',
        'get',
        0,
        const FuzzyScoreOptions(
          firstMatchCanBeWeak: true,
          boostFullMatch: true,
        ),
      )!;
      expect(get.score, 19);
      expect(createMatches(get), const <FuzzyMatch>[FuzzyMatch(0, 3)]);

      // `filters.test.ts` "HTML closing tag proposal filtered out #38880":
      // patternPos 2 skips the two leading tabs in the pattern.
      expectMatches(
        '\t\t<',
        '\t\t</body>',
        '\t\t^</body>',
        fuzzyScore,
        patternPos: 2,
      );
      expectMatches(
        '\t\t<',
        '\t\t</body>',
        '^\t^\t^</body>',
        fuzzyScore,
        patternPos: 0,
      );
    });

    test('invalid and empty patterns / candidates', () {
      // Upstream has no empty-pattern special case in fuzzyScore itself:
      // an empty pattern + empty patternStart fails the `patternStart >=
      // patternLen` guard (`filters.ts:700-702`).
      expect(score('', 'anything'), isNull);
      expect(score('a', ''), isNull);
      expect(score('no', 'match'), isNull);
      expect(score('zz', 'abc'), isNull);
      // `zz` vs `gamma` has the letters only once -> no match; `zz` vs `zz`
      // is a full match.
      expect(score('zz', 'gamma'), isNull);
      expect(score('zz', 'zz')!.score, 12);
      // `aa` vs `alpha` matches with both `a`s, weak negatives allowed.
      expect(score('aa', 'alpha')!.score, -5);
    });

    test('unicode and emoji separator handling (#113404)', () {
      // Port of `filters.test.ts` "Wrong highlight after emoji #113404".
      expectMatches(
        'di',
        '✨div classname=""></div>',
        '✨^d^iv classname=""></div>',
        fuzzyScore,
      );
      expectMatches(
        'di',
        'adiv classname=""></div>',
        'adiv classname=""></^d^iv>',
        fuzzyScore,
      );
    });

    test('128-character cap and long targets (#74133)', () {
      // Port of `filters.test.ts` "Autocompletion is matched against
      // truncated filterText to 54 characters #74133".
      const String long1 =
          'ffffffffffffffffffffffffffffbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbar_foo';
      const String long2 =
          'Affffffffffffffffffffffffffffbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbar_foo';
      const String long3 =
          'Gffffffffffffffffffffffffffffbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbarbar_foo';
      // Upstream caps wordLen at 128, so `foo` at offset 122 in the 125-char
      // target still matches; the 129-char target's `foo` (offset 126..129)
      // is outside the cap -> no match.
      final FuzzyScore long1Score = score('foo', long1)!;
      expect(long1Score.score, -122);
      expect(long1Score.matches, <int>[124, 123, 122]);
      expect(createMatches(long1Score), const <FuzzyMatch>[
        FuzzyMatch(122, 125),
      ]);
      final FuzzyScore long2Score = score('Aoo', long2)!;
      expect(long2Score.score, -120);
      expect(createMatches(long2Score), const <FuzzyMatch>[
        FuzzyMatch(0, 1),
        FuzzyMatch(121, 123),
      ]);
      expect(score('foo', long3), isNull);
      // The 128-character pattern cap: a 133-char word only sees the first
      // 128 characters; `b`..`foo` at offset 130 is invisible, `bb` matches
      // the visible prefix.
      expect(score('bb', '${'b' * 127}foo')!.score, 10);
      expect(score('foo', 'a' * 133), isNull);
    });
  });

  group('fuzzyScore upstream filters.test.ts match/highlight cases', () {
    test('fuzzyScore, #23215', () {
      expectMatches('tit', 'win.tit', 'win.^t^i^t', fuzzyScore);
      expectMatches('title', 'win.title', 'win.^t^i^t^l^e', fuzzyScore);
      expectMatches(
        'WordCla',
        'WordCharacterClassifier',
        '^W^o^r^dCharacter^C^l^assifier',
        fuzzyScore,
      );
      expectMatches(
        'WordCCla',
        'WordCharacterClassifier',
        '^W^o^r^d^Character^C^l^assifier',
        fuzzyScore,
      );
    });

    test('fuzzyScore, #23332', () {
      expectMatches('dete', '"editor.quickSuggestionsDelay"', null, fuzzyScore);
    });

    test('fuzzyScore, #23190', () {
      expectMatches(
        'c:\\do',
        '& \'C:\\Documents and Settings\'',
        '& \'^C^:^\\^D^ocuments and Settings\'',
        fuzzyScore,
      );
      expectMatches(
        'c:\\do',
        '& \'c:\\Documents and Settings\'',
        '& \'^c^:^\\^D^ocuments and Settings\'',
        fuzzyScore,
      );
    });

    test('fuzzyScore, #23581', () {
      expectMatches(
        'close',
        'css.lint.importStatement',
        '^css.^lint.imp^ort^Stat^ement',
        fuzzyScore,
      );
      expectMatches(
        'close',
        'css.colorDecorators.enable',
        '^css.co^l^orDecorator^s.^enable',
        fuzzyScore,
      );
      expectMatches(
        'close',
        'workbench.quickOpen.closeOnFocusOut',
        'workbench.quickOpen.^c^l^o^s^eOnFocusOut',
        fuzzyScore,
      );
      expectTopScore(fuzzyScore, 'close', 2, <String>[
        'css.lint.importStatement',
        'css.colorDecorators.enable',
        'workbench.quickOpen.closeOnFocusOut',
      ]);
    });

    test('fuzzyScore, #23458', () {
      expectMatches(
        'highlight',
        'editorHoverHighlight',
        'editorHover^H^i^g^h^l^i^g^h^t',
        fuzzyScore,
      );
      expectMatches(
        'hhighlight',
        'editorHoverHighlight',
        'editor^Hover^H^i^g^h^l^i^g^h^t',
        fuzzyScore,
      );
      expectMatches('dhhighlight', 'editorHoverHighlight', null, fuzzyScore);
    });

    test('fuzzyScore, #23746', () {
      expectMatches('-moz', '-moz-foo', '^-^m^o^z-foo', fuzzyScore);
      expectMatches('moz', '-moz-foo', '-^m^o^z-foo', fuzzyScore);
      expectMatches('moz', '-moz-animation', '-^m^o^z-animation', fuzzyScore);
      expectMatches('moza', '-moz-animation', '-^m^o^z-^animation', fuzzyScore);
    });

    test('fuzzyScore', () {
      expectMatches('ab', 'abA', '^a^bA', fuzzyScore);
      expectMatches('ccm', 'cacmelCase', '^ca^c^melCase', fuzzyScore);
      expectMatches('bti', 'the_black_knight', null, fuzzyScore);
      expectMatches('ccm', 'camelCase', null, fuzzyScore);
      expectMatches('cmcm', 'camelCase', null, fuzzyScore);
      expectMatches('BK', 'the_black_knight', 'the_^black_^knight', fuzzyScore);
      expectMatches('KeyboardLayout=', 'KeyboardLayout', null, fuzzyScore);
      expectMatches(
        'LLL',
        'SVisualLoggerLogsList',
        'SVisual^Logger^Logs^List',
        fuzzyScore,
      );
      expectMatches('LLLL', 'SVilLoLosLi', null, fuzzyScore);
      expectMatches('LLLL', 'SVisualLoggerLogsList', null, fuzzyScore);
      expectMatches('TEdit', 'TextEdit', '^Text^E^d^i^t', fuzzyScore);
      expectMatches('TEdit', 'TextEditor', '^Text^E^d^i^tor', fuzzyScore);
      expectMatches('TEdit', 'Textedit', '^Text^e^d^i^t', fuzzyScore);
      expectMatches('TEdit', 'text_edit', '^text_^e^d^i^t', fuzzyScore);
      expectMatches(
        'TEditDit',
        'TextEditorDecorationType',
        '^Text^E^d^i^tor^Decorat^ion^Type',
        fuzzyScore,
      );
      expectMatches(
        'TEdit',
        'TextEditorDecorationType',
        '^Text^E^d^i^torDecorationType',
        fuzzyScore,
      );
      expectMatches('Tedit', 'TextEdit', '^Text^E^d^i^t', fuzzyScore);
      expectMatches('ba', '?AB?', null, fuzzyScore);
      expectMatches(
        'bkn',
        'the_black_knight',
        'the_^black_^k^night',
        fuzzyScore,
      );
      expectMatches('bt', 'the_black_knight', 'the_^black_knigh^t', fuzzyScore);
      expectMatches('ccm', 'camelCasecm', '^camel^Casec^m', fuzzyScore);
      expectMatches('fdm', 'findModel', '^fin^d^Model', fuzzyScore);
      expectMatches('fob', 'foobar', '^f^oo^bar', fuzzyScore);
      expectMatches('fobz', 'foobar', null, fuzzyScore);
      expectMatches('foobar', 'foobar', '^f^o^o^b^a^r', fuzzyScore);
      expectMatches(
        'form',
        'editor.formatOnSave',
        'editor.^f^o^r^matOnSave',
        fuzzyScore,
      );
      expectMatches('g p', 'Git: Pull', '^Git:^ ^Pull', fuzzyScore);
      expectMatches('gip', 'Git: Pull', '^G^it: ^Pull', fuzzyScore);
      expectMatches('gp', 'Git: Pull', '^Git: ^Pull', fuzzyScore);
      expectMatches('gp', 'Git_Git_Pull', '^Git_Git_^Pull', fuzzyScore);
      expectMatches('is', 'ImportStatement', '^Import^Statement', fuzzyScore);
      expectMatches('is', 'isValid', '^i^sValid', fuzzyScore);
      expectMatches('lowrd', 'lowWord', '^l^o^wWo^r^d', fuzzyScore);
      expectMatches('myvable', 'myvariable', '^m^y^v^aria^b^l^e', fuzzyScore);
      expectMatches('no', '', null, fuzzyScore);
      expectMatches('no', 'match', null, fuzzyScore);
      expectMatches('ob', 'foobar', null, fuzzyScore);
      expectMatches(
        'sl',
        'SVisualLoggerLogsList',
        '^SVisual^LoggerLogsList',
        fuzzyScore,
      );
      expectMatches(
        'sllll',
        'SVisualLoggerLogsList',
        '^SVisua^l^Logger^Logs^List',
        fuzzyScore,
      );
      expectMatches('Three', 'HTMLHRElement', null, fuzzyScore);
      expectMatches('Three', 'Three', '^T^h^r^e^e', fuzzyScore);
      expectMatches('fo', 'barfoo', null, fuzzyScore);
      expectMatches('fo', 'bar_foo', 'bar_^f^oo', fuzzyScore);
      expectMatches('fo', 'bar_Foo', 'bar_^F^oo', fuzzyScore);
      expectMatches('fo', 'bar foo', 'bar ^f^oo', fuzzyScore);
      expectMatches('fo', 'bar.foo', 'bar.^f^oo', fuzzyScore);
      expectMatches('fo', 'bar/foo', 'bar/^f^oo', fuzzyScore);
      expectMatches('fo', 'bar\\foo', 'bar\\^f^oo', fuzzyScore);
    });

    test('fuzzyScore (first match can be weak)', () {
      expectMatches(
        'Three',
        'HTMLHRElement',
        'H^TML^H^R^El^ement',
        fuzzyScore,
        firstMatchCanBeWeak: true,
      );
      expectMatches(
        'tor',
        'constructor',
        'construc^t^o^r',
        fuzzyScore,
        firstMatchCanBeWeak: true,
      );
      expectMatches(
        'ur',
        'constructor',
        'constr^ucto^r',
        fuzzyScore,
        firstMatchCanBeWeak: true,
      );
      expectTopScore(fuzzyScore, 'tor', 2, <String>[
        'constructor',
        'Thor',
        'cTor',
      ]);
    });

    test('fuzzyScore, many matches', () {
      expectMatches(
        'aaaaaa',
        'a' * 329,
        '^a^a^a^a^a^a${'a' * 323}',
        fuzzyScore,
      );
    });

    test('Freeze when fjfj -> jfjf (#91807)', () {
      expectMatches('jfjfj', 'fjfjfjfjfjfjfjfjfjfjfj', null, fuzzyScore);
      expectMatches(
        'jfjfjfjfjfjfjfjfjfj',
        'fjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfj',
        null,
        fuzzyScore,
      );
      expectMatches(
        'jfjfjfjfjfjfjfjfjfjjfjfjfjfjfjfjfjfjfjjfjfjfjfjfjfjfjfjfjjfjfjfjfjfjfjfjfjfjjfjfjfjfjfjfjfjfjfjjfjfjfjfjfjfjfjfjfj',
        'fjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfj',
        null,
        fuzzyScore,
      );
      expectMatches(
        'jfjfjfjfjfjfjfjfjfj',
        'fJfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfj',
        'f^J^f^j^f^j^f^j^f^j^f^j^f^j^f^j^f^j^f^jfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfj',
        fuzzyScore,
      );
      expectMatches(
        'jfjfjfjfjfjfjfjfjfj',
        'fjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfj',
        'f^j^f^j^f^j^f^j^f^j^f^j^f^j^f^j^f^j^f^jfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfjfj',
        fuzzyScore,
        firstMatchCanBeWeak: true,
      );
    });

    test('fuzzyScore, issue #26423', () {
      expectMatches('baba', 'abababab', null, fuzzyScore);
      expectMatches(
        'fsfsfs',
        'dsafdsafdsafdsafdsafdsafdsafasdfdsa',
        null,
        fuzzyScore,
      );
      expectMatches(
        'fsfsfsfsfsfsfsf',
        'dsafdsafdsafdsafdsafdsafdsafasdfdsafdsafdsafdsafdsfdsafdsfdfdfasdnfdsajfndsjnafjndsajlknfdsa',
        null,
        fuzzyScore,
      );
    });

    test('Fuzzy IntelliSense matching vs Haxe metadata completion, #26995', () {
      expectMatches('f', ':Foo', ':^Foo', fuzzyScore);
      expectMatches('f', ':foo', ':^foo', fuzzyScore);
    });

    test('Separator only match should not be weak #79558', () {
      expectMatches('.', 'foo.bar', 'foo^.bar', fuzzyScore);
    });

    test('Cannot set property \'1\' of undefined, #26511', () {
      final String word = 'a' * 122; // `new Array(123).join('a')`
      final String pattern = 'a' * 119; // `new Array(120).join('a')`
      fuzzyScore(
        pattern,
        pattern.toLowerCase(),
        0,
        word,
        word.toLowerCase(),
        0,
      );
    });

    test('Vscode 1.12 no longer obeys sortText #26096', () {
      expectMatches('  ', '  group', null, fuzzyScore, patternPos: 2);
      expectMatches('  g', '  group', '  ^group', fuzzyScore, patternPos: 2);
      expectMatches('g', '  group', '  ^group', fuzzyScore);
      expectMatches('g g', '  groupGroup', null, fuzzyScore);
      expectMatches('g g', '  group Group', '  ^group^ ^Group', fuzzyScore);
      expectMatches(
        ' g g',
        '  group Group',
        '  ^group^ ^Group',
        fuzzyScore,
        patternPos: 1,
      );
      expectMatches('zz', 'zzGroup', '^z^zGroup', fuzzyScore);
      expectMatches('zzg', 'zzGroup', '^z^z^Group', fuzzyScore);
      expectMatches('g', 'zzGroup', 'zz^Group', fuzzyScore);
    });

    test('patternPos isn\'t working correctly #79815', () {
      expectMatches(':p'.substring(1), 'prop', '^prop', fuzzyScore);
      expectMatches(':p', 'prop', '^prop', fuzzyScore, patternPos: 1);
      expectMatches(':p', 'prop', null, fuzzyScore, patternPos: 2);
      expectMatches(
        ':p',
        'proP',
        'pro^P',
        fuzzyScore,
        patternPos: 1,
        wordPos: 1,
      );
      expectMatches(
        ':p',
        'aprop',
        'a^prop',
        fuzzyScore,
        patternPos: 1,
        firstMatchCanBeWeak: true,
      );
      expectMatches(
        ':p',
        'aprop',
        null,
        fuzzyScore,
        patternPos: 1,
        firstMatchCanBeWeak: false,
      );
    });

    test('topScore - fuzzyScore', () {
      expectTopScore(fuzzyScore, 'cons', 2, <String>[
        'ArrayBufferConstructor',
        'Console',
        'console',
      ]);
      expectTopScore(fuzzyScore, 'Foo', 1, <String>['foo', 'Foo', 'foo']);
      // #24904
      expectTopScore(fuzzyScore, 'onMess', 1, <String>[
        'onmessage',
        'onMessage',
        'onThisMegaEscape',
      ]);
      expectTopScore(fuzzyScore, 'CC', 1, <String>['camelCase', 'CamelCase']);
      expectTopScore(fuzzyScore, 'cC', 0, <String>['camelCase', 'CamelCase']);
      expectTopScore(fuzzyScore, 'p', 4, <String>[
        'parse',
        'posix',
        'pafdsa',
        'path',
        'p',
      ]);
      expectTopScore(fuzzyScore, 'pa', 0, <String>['parse', 'pafdsa', 'path']);
      // #14583
      expectTopScore(fuzzyScore, 'log', 3, <String>[
        'HTMLOptGroupElement',
        'ScrollLogicalPosition',
        'SVGFEMorphologyElement',
        'log',
        'logger',
      ]);
      expectTopScore(fuzzyScore, 'e', 2, <String>[
        'AbstractWorker',
        'ActiveXObject',
        'else',
      ]);
      // #14446
      expectTopScore(fuzzyScore, 'workbench.sideb', 1, <String>[
        'workbench.editor.defaultSideBySideLayout',
        'workbench.sideBar.location',
      ]);
      // #11423
      expectTopScore(fuzzyScore, 'editor.r', 2, <String>[
        'diffEditor.renderSideBySide',
        'editor.overviewRulerlanes',
        'editor.renderControlCharacter',
        'editor.renderWhitespace',
      ]);
      expectTopScore(fuzzyScore, '-mo', 1, <String>[
        '-ms-ime-mode',
        '-moz-columns',
      ]);
      // #14861
      expectTopScore(fuzzyScore, 'convertModelPosition', 0, <String>[
        'convertModelPositionToViewPosition',
        'convertViewToModelPosition',
      ]);
      // #14942
      expectTopScore(fuzzyScore, 'is', 0, <String>[
        'isValidViewletId',
        'import statement',
      ]);
      expectTopScore(fuzzyScore, 'title', 1, <String>[
        'files.trimTrailingWhitespace',
        'window.title',
      ]);
      expectTopScore(fuzzyScore, 'const', 1, <String>[
        'constructor',
        'const',
        'cuOnstrul',
      ]);
    });

    test('Unexpected suggestion scoring, #28791', () {
      expectTopScore(fuzzyScore, '_lines', 1, <String>[
        '_lineStarts',
        '_lines',
      ]);
      expectTopScore(fuzzyScore, '_lines', 1, <String>['_lineS', '_lines']);
      expectTopScore(fuzzyScore, '_lineS', 0, <String>['_lineS', '_lines']);
    });

    test('List highlight filter #66923', () {
      expectMatches(
        'foo',
        '${'bar' * 16}_foo',
        '${'bar' * 16}_^f^o^o',
        fuzzyScore,
      );
    });

    test('Suggestion is not highlighted #85826', () {
      const String expected = '^S^e^m^a^n^t^i^c^T^o^k^e^n^sEdits';
      expectMatches(
        'SemanticTokens',
        'SemanticTokensEdits',
        expected,
        fuzzyScore,
      );
      expectMatches(
        'SemanticTokens',
        'SemanticTokensEdits',
        expected,
        fuzzyScoreGracefulAggressive,
      );
    });

    test('Unexpected suggest highlighting #147423', () {
      expectMatches('i', 'machine/{id}', 'machine/{^id}', fuzzyScore);
      expectMatches('ok', 'obobobf{ok}/user', '^obobobf{o^k}/user', fuzzyScore);
    });
  });

  group('fuzzyScoreGraceful / fuzzyScoreGracefulAggressive', () {
    test('fuzzyScoreGraceful (upstream filters.test.ts)', () {
      expectMatches('rlut', 'result', null, fuzzyScore);
      expectMatches('rlut', 'result', '^res^u^l^t', fuzzyScoreGraceful);

      expectMatches('cno', 'console', '^co^ns^ole', fuzzyScore);
      expectMatches('cno', 'console', '^co^ns^ole', fuzzyScoreGraceful);
      expectMatches(
        'cno',
        'console',
        '^c^o^nsole',
        fuzzyScoreGracefulAggressive,
      );
      expectMatches('cno', 'co_new', '^c^o_^new', fuzzyScoreGraceful);
      expectMatches('cno', 'co_new', '^c^o_^new', fuzzyScoreGracefulAggressive);
    });

    test('exact graceful / aggressive scores', () {
      FuzzyScore? call(FuzzyScorer scorer, String pattern, String word) {
        return scorer(
          pattern,
          pattern.toLowerCase(),
          0,
          word,
          word.toLowerCase(),
          0,
          const FuzzyScoreOptions(
            firstMatchCanBeWeak: false,
            boostFullMatch: true,
          ),
        );
      }

      // `rlut` vs `result`: strict fails (no `l` after `u`), graceful maps
      // `u`/`l` by swapping? Upstream result: score -3 highlights [0,3,4,5].
      expect(call(fuzzyScore, 'rlut', 'result'), isNull);
      final FuzzyScore rlut = call(fuzzyScoreGraceful, 'rlut', 'result')!;
      expect(rlut.score, -3);
      expect(createMatches(rlut), const <FuzzyMatch>[
        FuzzyMatch(0, 1),
        FuzzyMatch(3, 6),
      ]);

      // `cno` vs `console`: strict -8 scattered; aggressive permutation swaps
      // to `con` -> contiguous prefix at score 15.
      expect(call(fuzzyScore, 'cno', 'console')!.score, -8);
      final FuzzyScore aggressive = call(
        fuzzyScoreGracefulAggressive,
        'cno',
        'console',
      )!;
      expect(aggressive.score, 15);
      expect(aggressive.matches, <int>[2, 1, 0]);
      expect(createMatches(aggressive), const <FuzzyMatch>[FuzzyMatch(0, 3)]);

      // `cno` vs `co_new`: strict null, graceful/aggressive score 8 with
      // highlights [0,2)+[3,4).
      expect(call(fuzzyScore, 'cno', 'co_new'), isNull);
      final FuzzyScore graceful = call(fuzzyScoreGraceful, 'cno', 'co_new')!;
      expect(graceful.score, 8);
      expect(graceful.matches, <int>[3, 1, 0]);
      expect(createMatches(graceful), const <FuzzyMatch>[
        FuzzyMatch(0, 2),
        FuzzyMatch(3, 4),
      ]);
      expect(call(fuzzyScoreGracefulAggressive, 'cno', 'co_new')!.score, 8);
    });
  });

  group('anyScore and createMatches', () {
    test('anyScore does not require a strong first match', () {
      // `filters.test.ts` "anyScore should not require a strong first match".
      expectMatches('bar', 'foobAr', 'foo^b^A^r', anyScoreAsScorer);
      expectMatches('bar', 'foobar', 'foo^b^a^r', anyScoreAsScorer);

      // `filters.test.ts` "IntelliSense completion not correctly highlighting
      // text in front of cursor #115250": `.lo` vs `log` starts at patternPos
      // 1, `.` vs `log` scans all starts and returns [0, wordPos].
      expectMatches('.lo', 'log', '^l^og', anyScoreAsScorer);
      expectMatches('.', 'log', 'log', anyScoreAsScorer);
    });

    test('anyScore exact scores / fallback tuple', () {
      final FuzzyScore aa = anyScore('aa', 'aa', 0, 'alpha', 'alpha', 0);
      expect(aa.score, -5);
      expect(aa.matches, <int>[4, 0]);
      expect(createMatches(aa), const <FuzzyMatch>[
        FuzzyMatch(0, 1),
        FuzzyMatch(4, 5),
      ]);

      // No match at any pattern start -> upstream `[0, wordPos]`.
      final FuzzyScore none = anyScore('zz', 'zz', 0, 'alpha', 'alpha', 0);
      expect(none.score, 0);
      expect(none.wordStart, 0);
      expect(none.matches, isEmpty);
      expect(createMatches(none), isEmpty);

      // `_lines` vs `_lineS` has a strong match at pattern start 0 and the
      // label difference is highlighted after the pattern was extended.
      final FuzzyScore lineS = anyScore(
        '_lines',
        '_lines',
        0,
        '_lineS',
        '_lines',
        0,
      );
      expect(lineS.score, 42);
      expect(createMatches(lineS), const <FuzzyMatch>[FuzzyMatch(0, 6)]);

      // `filters.test.ts` "anyScore..." default tuple for unmatched is
      // distinct from `FuzzyScore.Default` (-100).
      expect(createMatches(FuzzyScore.defaultScore), isEmpty);
      expect(FuzzyScore.defaultScore.isDefault, isTrue);
      expect(FuzzyScore.defaultScore.score, -100);
      expect(FuzzyScore.defaultScore.wordStart, 0);
    });

    test('createMatches merges adjacent matches and offsets by wordStart', () {
      final FuzzyScore score = fuzzyScore(
        'fb',
        'fb',
        0,
        'fooBar',
        'foobar',
        0,
      )!;
      expect(createMatches(score), const <FuzzyMatch>[
        FuzzyMatch(0, 1),
        FuzzyMatch(3, 4),
      ]);
      expect(createMatches(null), isEmpty);
      // wordStart offsets every match (`createMatches` `score[i] + wordPos`).
      final FuzzyScore shifted = fuzzyScore(':p', ':p', 1, 'proP', 'prop', 1)!;
      expect(shifted.wordStart, 1);
      expect(createMatches(shifted), const <FuzzyMatch>[FuzzyMatch(3, 4)]);
    });
  });

  group('matchOnWordStartOnly via fuzzyMatchScore (suggest option)', () {
    test('default (true = upstream firstMatchCanBeWeak false) matches', () {
      // Default is the upstream default `matchOnWordStartOnly: true`.
      expect(fuzzyMatchScore('c', 'Console'), 0);
      expect(fuzzyMatchScore('c', 'description'), isNull);
      expect(fuzzyMatchScore('a', 'beta'), isNull);
      // Later characters may match mid-word: `fb` vs `fooBar` = 2.
      expect(fuzzyMatchScore('fb', 'fooBar'), 2);
      expect(fuzzyMatchScore('foo', 'fooBar'), 18);
    });

    test('matchOnWordStartOnly: false allows weak first matches', () {
      expect(
        fuzzyMatchScore('c', 'description', matchOnWordStartOnly: false),
        -12,
      );
      expect(fuzzyMatchScore('a', 'beta', matchOnWordStartOnly: false), -12);
      expect(
        fuzzyMatchScore('tor', 'constructor', matchOnWordStartOnly: false),
        -13,
      );
      // The option never weakens a strong match: `c` vs `Console` = 0 still.
      expect(fuzzyMatchScore('c', 'Console', matchOnWordStartOnly: false), 0);
      // Empty pattern: the old wrapper returns 0; upstream fuzzyScore itself
      // rejects the empty pattern (`patternStart >= patternLen`), so the
      // wrapper keeps its pre-existing "empty pattern matches" contract.
      expect(fuzzyMatchScore('', 'anything'), 0);
      expect(fuzzyMatchScore('', 'anything', matchOnWordStartOnly: false), 0);
    });

    test('exact old-vs-upstream mismatches (RED-before evidence)', () {
      // Old approximation scores vs upstream exact integers:
      //   foo/fooBar: old = 3*1 + 12 (i==0) + 2*6 (consecutive) = 27,
      //   minus length/16 = 27 - 0 = 27; upstream = 18.
      expect(fuzzyMatchScore('foo', 'fooBar'), 18);
      //   fb/fooBar: old = 1+12+4 (f at 0) + 1+4 (b word start) = 22;
      //   upstream = 2.
      expect(fuzzyMatchScore('fb', 'fooBar'), 2);
      //   a/beta (weak): old = 1+4 = 5; upstream = -12.
      expect(fuzzyMatchScore('a', 'beta', matchOnWordStartOnly: false), -12);
      //   c/Console: old = 1+12 = 13; upstream = 0 (case differs).
      expect(fuzzyMatchScore('c', 'Console'), 0);
      //   foo/foo (full match): old = 1+12 + 2*6 = 25; upstream = 20.
      expect(fuzzyMatchScore('foo', 'foo'), 20);
      //   Three/HTMLHRElement weak: old matches (first T mid-word accepted
      //   when weak, i==1 neither 0 nor boundary => 1; then 4 more...) ->
      //   non-null; upstream weak = -15.
      expect(
        fuzzyMatchScore('Three', 'HTMLHRElement', matchOnWordStartOnly: false),
        -15,
      );
      //   xfooBar strict: old null (first match mid-word), upstream null too.
      expect(fuzzyMatchScore('foo', 'xfooBar'), isNull);
    });

    test('filterGraceful selects fuzzyScoreGracefulAggressive', () {
      // `rlut` vs `result`: strict fails, graceful matches with score -3.
      expect(fuzzyMatchScore('rlut', 'result'), isNull);
      expect(fuzzyMatchScore('rlut', 'result', filterGraceful: true), -3);
      // `cno` vs `console`: strict -8, aggressive picks the `con` alignment 15.
      expect(fuzzyMatchScore('cno', 'console'), -8);
      expect(fuzzyMatchScore('cno', 'console', filterGraceful: true), 15);
    });

    test('fuzzyMatchIndices uses the upstream alignment', () {
      // `cno` vs `console` strict: upstream backtracking picks [0, 2, 4]
      // (not the greedy old scan).
      expect(fuzzyMatchIndices('cno', 'console'), <int>[0, 2, 4]);
      expect(fuzzyMatchIndices('fb', 'fooBar'), <int>[0, 3]);
      expect(fuzzyMatchIndices('zz', 'foo'), isEmpty);
      // `TEdit` vs `TextEditor` upstream highlights ^Text^E^d^i^tor.
      expect(fuzzyMatchIndices('TEdit', 'TextEditor'), <int>[0, 4, 5, 6, 7]);
    });
  });

  group('CompletionModel suggest scoring helpers', () {
    test('scoreSuggestItem ranks by filterText and highlights the label', () {
      // `completionModel.ts:203-214`: filterText ranks, label re-scored with
      // anyScore for highlights. `aa` matches `alpha`'s filterText `aa`
      // fully (score 12) while highlights come from the label `alpha`
      // (`aa` matches a...a at indices 0 and 4 -> anyScore -5).
      final FuzzyScore? item = scoreSuggestItem(
        'aa',
        label: 'alpha',
        filterText: 'aa',
      );
      expect(item, isNotNull);
      expect(item!.score, 12);
      expect(createMatches(item), const <FuzzyMatch>[
        FuzzyMatch(0, 1),
        FuzzyMatch(4, 5),
      ]);

      // filterText equals label (case-insensitively) -> filter match is used
      // for both rank and highlights.
      final FuzzyScore? same = scoreSuggestItem(
        'fb',
        label: 'fooBar',
        filterText: 'FOOBAR',
      );
      // FilterText differs from the label only in case; `compareIgnoreCase`
      // treats them as equal (highlights = filter match), and the score keeps
      // the case-sensitive penalties of `fb` vs `FOOBAR` (-4).
      expect(same!.score, -4);
      expect(createMatches(same), const <FuzzyMatch>[
        FuzzyMatch(0, 1),
        FuzzyMatch(3, 4),
      ]);

      // No filterText -> score/rank/highlights against the label.
      final FuzzyScore? labelOnly = scoreSuggestItem('fb', label: 'fooBar');
      expect(labelOnly!.score, 2);
      expect(createMatches(labelOnly), const <FuzzyMatch>[
        FuzzyMatch(0, 1),
        FuzzyMatch(3, 4),
      ]);

      // filterText matches but neither label nor filterText through anyScore
      // -> item matches with rank from filterText, zero highlights.
      final FuzzyScore? noLabel = scoreSuggestItem(
        'zz',
        label: 'gamma',
        filterText: 'zz',
      );
      expect(noLabel, isNotNull);
      expect(noLabel!.score, 12);
      expect(noLabel.matches, isEmpty);
      expect(createMatches(noLabel), isEmpty);

      // filterText no match -> item filtered out entirely (`match == null`).
      expect(
        scoreSuggestItem('zz', label: 'alpha', filterText: 'beta'),
        isNull,
      );
    });

    test(
      'scoreSuggestItem honours matchOnWordStartOnly and filterGraceful',
      () {
        // Strict (default): `c` vs `description` has no strong first match.
        expect(
          scoreSuggestItem(
            'c',
            label: 'description',
            filterText: 'description',
          ),
          isNull,
        );
        // Weak: matches with upstream score -12.
        final FuzzyScore? weak = scoreSuggestItem(
          'c',
          label: 'description',
          filterText: 'description',
          matchOnWordStartOnly: false,
        );
        expect(weak!.score, -12);
        // filterGraceful aggressive alignment: `cno` vs `console` = 15.
        final FuzzyScore? aggressive = scoreSuggestItem(
          'cno',
          label: 'console',
          filterGraceful: true,
        );
        expect(aggressive!.score, 15);
        // strict: -8.
        expect(scoreSuggestItem('cno', label: 'console')!.score, -8);
      },
    );

    test('compareIgnoreCase mirrors upstream ASCII/non-ASCII rules', () {
      expect(compareIgnoreCase('foo', 'FOO'), 0);
      expect(compareIgnoreCase('fooBar', 'FOOBAR'), 0);
      expect(compareIgnoreCase('foo', 'fooBar'), -1);
      expect(compareIgnoreCase('fooBar', 'foo'), 1);
      expect(
        compareIgnoreCase('a', 'b'),
        'A'.codeUnitAt(0) - 'B'.codeUnitAt(0),
      );
      // Non-ASCII code units compare lowercased substrings.
      expect(compareIgnoreCase('Ä', 'ä'), 0);
      expect(compareIgnoreCase('ä', 'b'), 130);
    });
  });

  group('suggest ranking by fuzzyMatchScore matches upstream ordering', () {
    test('candidate lists sort by upstream score descending', () {
      List<String> sorted(String pattern, List<String> words) {
        final List<(String, int)> scored = <(String, int)>[];
        for (final String w in words) {
          final int? score = fuzzyMatchScore(pattern, w);
          if (score != null) scored.add((w, score));
        }
        scored.sort((a, b) => b.$2.compareTo(a.$2));
        return <String>[for (final (String w, int _) in scored) w];
      }

      // `assertTopScore` cases in list form.
      expect(
        sorted('cons', <String>[
          'ArrayBufferConstructor',
          'Console',
          'console',
        ]),
        <String>['console', 'Console', 'ArrayBufferConstructor'],
      );
      expect(sorted('Foo', <String>['foo', 'Foo', 'foo'])[0], 'Foo');
      expect(
        sorted('log', <String>[
          'HTMLOptGroupElement',
          'ScrollLogicalPosition',
          'SVGFEMorphologyElement',
          'log',
          'logger',
        ]),
        <String>['log', 'logger', 'ScrollLogicalPosition'],
      );
      expect(
        sorted('is', <String>['isValidViewletId', 'import statement'])[0],
        'isValidViewletId',
      );
      expect(sorted('_lines', <String>['_lineStarts', '_lines'])[0], '_lines');
      // Weak first match ranks below strong matches:
      // `a` vs [`beta`, `alpha`, `a`] weak -> `a` (4), `alpha` (2), `beta` (-12).
      final List<String> weakSorted = <String>['beta', 'alpha', 'a']
        ..sort((a, b) {
          final int sa = fuzzyMatchScore('a', a, matchOnWordStartOnly: false)!;
          final int sb = fuzzyMatchScore('a', b, matchOnWordStartOnly: false)!;
          return sb.compareTo(sa);
        });
      expect(weakSorted, <String>['a', 'alpha', 'beta']);
      // Strict rejects `beta` entirely.
      expect(fuzzyMatchScore('a', 'beta'), isNull);
    });

    test('suggest list ordering with graceful+tie semantics', () {
      // `rlut` matches only with graceful; `result` scores -3, `rutil` fails
      // (no `l`), `rlut` itself full match 28.
      final List<String> words = <String>['result', 'rutil', 'rlut'];
      final List<(String, int?)> scored = <(String, int?)>[
        for (final String w in words)
          (w, fuzzyMatchScore('rlut', w, filterGraceful: true)),
      ];
      expect(scored, <(String, int?)>[
        ('result', -3),
        ('rutil', null),
        ('rlut', 28),
      ]);
    });
  });
}
