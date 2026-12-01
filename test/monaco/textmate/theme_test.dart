// Behaviour matrix for theme resolution, checked against the real TS output.
//
// `theme_golden.json` was produced by running vscode-textmate's own `Theme` over
// three upstream theme files, so these assertions are a replay, not a restatement
// of what the port happens to do. That distinction matters for theming: the
// specificity ordering in `ThemeTrieElement._cmpBySpecificity` is easy to write
// plausibly and get wrong, and only a real theme exposes the difference.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/textmate/encoded_token_attributes.dart'
    show FontStyle;
import 'package:semi_design_flutter/src/monaco/textmate/parse_raw_grammar.dart'
    show parseRawGrammar;
import 'package:semi_design_flutter/src/monaco/textmate/theme.dart';

const String _goldenPath = 'test/monaco/textmate/theme_golden.json';
const String _themesRoot = '/tmp/ref-vscode-textmate/src';

List<dynamic> _loadGolden() =>
    jsonDecode(File(_goldenPath).readAsStringSync()) as List<dynamic>;

Theme? _loadTheme(String relative) {
  final File f = File('$_themesRoot/$relative');
  if (!f.existsSync()) return null;
  final String content = f.readAsStringSync();
  // `parseRawGrammar` dispatches on the path suffix, so it reads both the JSON and
  // the plist themes even though its name says "grammar".
  return Theme.createFromRawTheme(parseRawGrammar(content, relative));
}

ScopeStack? _stack(List<dynamic> scopes) {
  ScopeStack? stack;
  for (final Object? s in scopes) {
    stack = stack == null
        ? ScopeStack(null, s! as String)
        : stack.push(s! as String);
  }
  return stack;
}

void main() {
  group('parseTheme', () {
    test('a setting without a scope becomes the defaults rule', () {
      final List<ParsedThemeRule> rules = parseTheme(<String, Object?>{
        'settings': <Object?>[
          <String, Object?>{'settings': <String, Object?>{'foreground': '#ff0000'}},
        ],
      });
      expect(rules, hasLength(1));
      expect(rules.single.scope, '');
      expect(rules.single.foreground, '#ff0000');
    });

    test('a comma-separated scope string yields one rule per selector', () {
      final List<ParsedThemeRule> rules = parseTheme(<String, Object?>{
        'settings': <Object?>[
          <String, Object?>{
            'scope': 'a.b, c.d',
            'settings': <String, Object?>{'foreground': '#00ff00'},
          },
        ],
      });
      expect(rules.map((ParsedThemeRule r) => r.scope), <String>['a.b', 'c.d']);
    });

    test('leading and trailing commas are stripped', () {
      final List<ParsedThemeRule> rules = parseTheme(<String, Object?>{
        'settings': <Object?>[
          <String, Object?>{
            'scope': ',a.b,',
            'settings': <String, Object?>{'foreground': '#00ff00'},
          },
        ],
      });
      expect(rules.map((ParsedThemeRule r) => r.scope), <String>['a.b']);
    });

    test('a parented selector records the parent scopes deepest-first', () {
      final List<ParsedThemeRule> rules = parseTheme(<String, Object?>{
        'settings': <Object?>[
          <String, Object?>{
            'scope': 'a.b c.d e.f',
            'settings': <String, Object?>{'foreground': '#0000ff'},
          },
        ],
      });
      expect(rules.single.scope, 'e.f');
      expect(rules.single.parentScopes, <String>['c.d', 'a.b']);
    });

    test('fontStyle words are OR-ed into a mask', () {
      final List<ParsedThemeRule> rules = parseTheme(<String, Object?>{
        'settings': <Object?>[
          <String, Object?>{
            'scope': 'x',
            'settings': <String, Object?>{'fontStyle': 'italic bold underline'},
          },
        ],
      });
      expect(
        rules.single.fontStyle,
        FontStyle.italic | FontStyle.bold | FontStyle.underline,
      );
    });

    test('an absent fontStyle is NotSet, an empty one is None', () {
      final List<ParsedThemeRule> rules = parseTheme(<String, Object?>{
        'settings': <Object?>[
          <String, Object?>{
            'scope': 'a',
            'settings': <String, Object?>{'foreground': '#111111'},
          },
          <String, Object?>{
            'scope': 'b',
            'settings': <String, Object?>{'fontStyle': ''},
          },
        ],
      });
      expect(rules[0].fontStyle, FontStyle.notSet);
      expect(rules[1].fontStyle, FontStyle.none);
    });

    test('an invalid colour is ignored rather than stored', () {
      final List<ParsedThemeRule> rules = parseTheme(<String, Object?>{
        'settings': <Object?>[
          <String, Object?>{
            'scope': 'a',
            'settings': <String, Object?>{'foreground': 'red'},
          },
        ],
      });
      expect(rules.single.foreground, isNull);
    });

    test('a null or malformed theme yields no rules', () {
      expect(parseTheme(null), isEmpty);
      expect(parseTheme(<String, Object?>{}), isEmpty);
      expect(parseTheme(<String, Object?>{'settings': 'nope'}), isEmpty);
    });
  });

  group('ColorMap', () {
    test('interning is case-insensitive and 1-based', () {
      final Theme t = Theme.createFromRawTheme(<String, Object?>{
        'settings': <Object?>[
          <String, Object?>{'settings': <String, Object?>{'foreground': '#aabbcc'}},
          <String, Object?>{
            'scope': 'x',
            'settings': <String, Object?>{'foreground': '#AAbbcc'},
          },
        ],
      });
      // Both spellings resolve to one entry. Index 0 is the null sentinel.
      final List<String?> colors = t.getColorMap();
      expect(colors.first, isNull);
      expect(colors.where((String? c) => c == '#AABBCC'), hasLength(1));
    });

    test('a frozen map rejects a colour it does not know', () {
      final ThemeStyleAttributes defaults = ThemeStyleAttributes(
        fontStyle: FontStyle.none,
        foregroundId: 0,
        backgroundId: 0,
        fontFamily: '',
        fontSize: 0,
        lineHeight: 0,
      );
      // A frozen map always throws when the default #000000 is absent, because id 0
      // is falsy in the TS lookup this port reproduces.
      expect(
        () => Theme.createFromParsedTheme(<ParsedThemeRule>[], <String>['#123456']),
        throwsA(isA<StateError>()),
      );
      // Even a map that *contains* the default throws: the lookup finds id 0, `if
      // (value)` reads it as falsy, and the frozen branch rejects it. Verified
      // against the TS implementation, which throws for every non-empty colour map
      // when the theme has no explicit default. Reproduced, not fixed.
      expect(
        () => Theme.createFromParsedTheme(
            <ParsedThemeRule>[], <String>['#000000', '#123456']),
        throwsA(isA<StateError>()),
      );
      expect(defaults.fontStyle, FontStyle.none);
    });
  });

  group('matching rules', () {
    late Theme theme;

    setUp(() {
      theme = Theme.createFromRawTheme(<String, Object?>{
        'settings': <Object?>[
          <String, Object?>{
            'settings': <String, Object?>{
              'foreground': '#000000',
              'background': '#ffffff',
            },
          },
          <String, Object?>{
            'scope': 'source',
            'settings': <String, Object?>{'foreground': '#111111'},
          },
          <String, Object?>{
            'scope': 'comment',
            'settings': <String, Object?>{'foreground': '#222222'},
          },
          <String, Object?>{
            'scope': 'source comment',
            'settings': <String, Object?>{'fontStyle': 'italic'},
          },
          <String, Object?>{
            'scope': 'string',
            'settings': <String, Object?>{'foreground': '#333333'},
          },
        ],
      });
    });

    test('a bare scope matches itself and its descendants', () {
      expect(theme.match(ScopeStack(null, 'source'))!.foregroundId, isNot(0));
      expect(
        theme.match(ScopeStack(const ScopeStack(null, 'source'), 'source.js'))!
            .foregroundId,
        isNot(0),
      );
    });

    test('a sibling prefix does not match', () {
      // `sourc` must not match `source`; that is the dot guard in `_matchesScope`.
      //
      // The result is not null: the trie's root main rule matches every scope and
      // carries only sentinels, so a non-match shows up as an all-unset style
      // rather than as a missing one. Returning null here was my wrong expectation.
      final ThemeStyleAttributes? r = theme.match(ScopeStack(null, 'sourc'));
      expect(r, isNotNull);
      expect(r!.foregroundId, 0);
      expect(r.fontStyle, FontStyle.notSet);
    });

    test('a parent selector applies only under that parent', () {
      final ScopeStack underSource =
          ScopeStack(const ScopeStack(null, 'source'), 'comment.line');
      final ScopeStack underOther =
          ScopeStack(const ScopeStack(null, 'other'), 'comment.line');
      // Both get the comment foreground; only the one under `source` gets italic.
      expect(theme.match(underSource)!.fontStyle, FontStyle.italic);
      expect(theme.match(underOther)!.fontStyle, FontStyle.notSet);
    });

    test('the null stack resolves to the defaults', () {
      final ThemeStyleAttributes? d = theme.match(null);
      expect(d, isNotNull);
      expect(d!.fontStyle, FontStyle.none);
    });
  });

  group('replay against the TS implementation', () {
    final List<dynamic> golden = _loadGolden();

    for (final dynamic entry in golden) {
      final Map<String, dynamic> e = entry as Map<String, dynamic>;
      final String themePath = e['theme'] as String;
      final List<dynamic> expectedResults = e['results'] as List<dynamic>;
      final List<dynamic> expectedColorMap = e['colorMap'] as List<dynamic>;

      test('$themePath', () {
        final Theme? theme = _loadTheme(themePath);
        if (theme == null) {
          markTestSkipped('themes not available at $_themesRoot');
          return;
        }

        expect(theme.getColorMap(), expectedColorMap,
            reason: 'colour ids decide token colours');

        for (final dynamic raw in expectedResults) {
          final Map<String, dynamic> r = raw as Map<String, dynamic>;
          final ScopeStack? stack = _stack(r['scopes'] as List<dynamic>);
          final ThemeStyleAttributes? actual = theme.match(stack);

          expect(actual?.fontStyle, r['fontStyle'],
              reason: 'fontStyle for ${r['scopes']}');
          expect(actual?.foregroundId, r['foregroundId'],
              reason: 'foregroundId for ${r['scopes']}');
          expect(actual?.backgroundId, r['backgroundId'],
              reason: 'backgroundId for ${r['scopes']}');
        }
      });
    }
  });
}
