// Monaco's two built-in themes, ported 1:1 from VSCode.
//
// Reference: `src/vs/editor/standalone/common/themes.ts` (the `vs` and `vs_dark`
// exports). Each theme has two halves:
//
//   * chrome — background, foreground, selection, current line, indent guides;
//     these live in [SemiCodeTheme] and drive the editor's own layers;
//   * tokens — `rules[]`, the colours the tokenizer paints scopes with.
//
// The chrome half is what [SemiCodeView] uses by default (see
// [SemiCodeTheme.vs]); the token half is exposed as a [RawTheme] so it can be fed
// straight to the TextMate pipeline via [MonacoTheme.textMateTheme].
//
// Note on the token rules: Monaco's rules are keyed by *Monaco token names*
// (`string`, `keyword.flow`, `type`, …), not full TextMate scope paths. They are
// translated to TextMate selectors verbatim, and TextMate's own prefix matching
// (`string` matches `string.quoted.double`) makes the common cases line up.

import 'package:flutter/widgets.dart' show Brightness;

import '../textmate/textmate.dart' show IOnigLib, RawGrammar, RawTheme;
import 'semi_code_view.dart';
import 'textmate_code_theme.dart';

/// A complete Monaco theme: editor chrome plus token colours.
class MonacoTheme {
  const MonacoTheme({
    required this.id,
    required this.isDark,
    required this.semiTheme,
    required this.tokenTheme,
  });

  /// Monaco's theme id: `'vs'` or `'vs-dark'`.
  final String id;

  /// Whether the theme belongs to the dark base.
  final bool isDark;

  /// Background / selection / current-line colours for the editor frame.
  final SemiCodeTheme semiTheme;

  /// `rules[]` translated to a TextMate `IRawTheme`.
  final RawTheme tokenTheme;

  /// Builds the highlighter for [rawGrammar] with this theme's token colours and
  /// matching editor chrome.
  ///
  /// The caller owns the returned instance and must [TextMateCodeTheme.dispose] it.
  TextMateCodeTheme textMateTheme(
    RawGrammar rawGrammar, {
    String? scopeName,
    IOnigLib? onigLib,
  }) =>
      TextMateCodeTheme.fromGrammar(
        rawGrammar: rawGrammar,
        rawTheme: tokenTheme,
        scopeName: scopeName,
        semiTheme: semiTheme,
        onigLib: onigLib,
      );

  @override
  String toString() => 'MonacoTheme($id)';
}

/// VSCode / Monaco's built-in themes.
abstract final class MonacoThemes {
  /// 1:1: `vs`.
  static const MonacoTheme vs = MonacoTheme(
    id: 'vs',
    isDark: false,
    semiTheme: SemiCodeTheme.vs,
    tokenTheme: _vsTokenTheme,
  );

  /// 1:1: `vs_dark` (Monaco id `vs-dark`).
  static const MonacoTheme vsDark = MonacoTheme(
    id: 'vs-dark',
    isDark: true,
    semiTheme: SemiCodeTheme.vsDark,
    tokenTheme: _vsDarkTokenTheme,
  );

  /// The built-in theme matching a [Brightness].
  static MonacoTheme of(Brightness brightness) =>
      brightness == Brightness.dark ? vsDark : vs;
}

// ---------------------------------------------------------------------------
// `vs`
// ---------------------------------------------------------------------------

const RawTheme _vsTokenTheme = <String, Object?>{
  'name': 'vs',
  'settings': <Object?>[
    <String, Object?>{
      'settings': <String, Object?>{
        'foreground': '#000000',
        'background': '#fffffe',
      },
    },
    <String, Object?>{
      'scope': 'invalid',
      'settings': <String, Object?>{'foreground': '#cd3131'},
    },
    <String, Object?>{
      'scope': 'emphasis',
      'settings': <String, Object?>{'fontStyle': 'italic'},
    },
    <String, Object?>{
      'scope': 'strong',
      'settings': <String, Object?>{'fontStyle': 'bold'},
    },
    <String, Object?>{
      'scope': 'variable',
      'settings': <String, Object?>{'foreground': '#001188'},
    },
    <String, Object?>{
      'scope': 'variable.predefined',
      'settings': <String, Object?>{'foreground': '#4864AA'},
    },
    <String, Object?>{
      'scope': 'constant',
      'settings': <String, Object?>{'foreground': '#dd0000'},
    },
    <String, Object?>{
      'scope': 'comment',
      'settings': <String, Object?>{'foreground': '#008000'},
    },
    <String, Object?>{
      'scope': 'number',
      'settings': <String, Object?>{'foreground': '#098658'},
    },
    <String, Object?>{
      'scope': 'number.hex',
      'settings': <String, Object?>{'foreground': '#3030c0'},
    },
    <String, Object?>{
      'scope': 'regexp',
      'settings': <String, Object?>{'foreground': '#800000'},
    },
    <String, Object?>{
      'scope': 'annotation',
      'settings': <String, Object?>{'foreground': '#808080'},
    },
    <String, Object?>{
      'scope': 'type',
      'settings': <String, Object?>{'foreground': '#008080'},
    },
    <String, Object?>{
      'scope': 'delimiter',
      'settings': <String, Object?>{'foreground': '#000000'},
    },
    <String, Object?>{
      'scope': 'delimiter.html',
      'settings': <String, Object?>{'foreground': '#383838'},
    },
    <String, Object?>{
      'scope': 'delimiter.xml',
      'settings': <String, Object?>{'foreground': '#0000FF'},
    },
    <String, Object?>{
      'scope': 'tag',
      'settings': <String, Object?>{'foreground': '#800000'},
    },
    <String, Object?>{
      'scope': 'tag.id.pug',
      'settings': <String, Object?>{'foreground': '#4F76AC'},
    },
    <String, Object?>{
      'scope': 'tag.class.pug',
      'settings': <String, Object?>{'foreground': '#4F76AC'},
    },
    <String, Object?>{
      'scope': 'meta.scss',
      'settings': <String, Object?>{'foreground': '#800000'},
    },
    <String, Object?>{
      'scope': 'metatag',
      'settings': <String, Object?>{'foreground': '#e00000'},
    },
    <String, Object?>{
      'scope': 'metatag.content.html',
      'settings': <String, Object?>{'foreground': '#FF0000'},
    },
    <String, Object?>{
      'scope': 'metatag.html',
      'settings': <String, Object?>{'foreground': '#808080'},
    },
    <String, Object?>{
      'scope': 'metatag.xml',
      'settings': <String, Object?>{'foreground': '#808080'},
    },
    <String, Object?>{
      'scope': 'metatag.php',
      'settings': <String, Object?>{'fontStyle': 'bold'},
    },
    <String, Object?>{
      'scope': 'key',
      'settings': <String, Object?>{'foreground': '#863B00'},
    },
    <String, Object?>{
      'scope': 'string.key.json',
      'settings': <String, Object?>{'foreground': '#A31515'},
    },
    <String, Object?>{
      'scope': 'string.value.json',
      'settings': <String, Object?>{'foreground': '#0451A5'},
    },
    <String, Object?>{
      'scope': 'attribute.name',
      'settings': <String, Object?>{'foreground': '#FF0000'},
    },
    <String, Object?>{
      'scope': 'attribute.value',
      'settings': <String, Object?>{'foreground': '#0451A5'},
    },
    <String, Object?>{
      'scope': 'attribute.value.number',
      'settings': <String, Object?>{'foreground': '#098658'},
    },
    <String, Object?>{
      'scope': 'attribute.value.unit',
      'settings': <String, Object?>{'foreground': '#098658'},
    },
    <String, Object?>{
      'scope': 'attribute.value.html',
      'settings': <String, Object?>{'foreground': '#0000FF'},
    },
    <String, Object?>{
      'scope': 'attribute.value.xml',
      'settings': <String, Object?>{'foreground': '#0000FF'},
    },
    <String, Object?>{
      'scope': 'string',
      'settings': <String, Object?>{'foreground': '#A31515'},
    },
    <String, Object?>{
      'scope': 'string.html',
      'settings': <String, Object?>{'foreground': '#0000FF'},
    },
    <String, Object?>{
      'scope': 'string.sql',
      'settings': <String, Object?>{'foreground': '#FF0000'},
    },
    <String, Object?>{
      'scope': 'string.yaml',
      'settings': <String, Object?>{'foreground': '#0451A5'},
    },
    <String, Object?>{
      'scope': 'keyword',
      'settings': <String, Object?>{'foreground': '#0000FF'},
    },
    <String, Object?>{
      'scope': 'keyword.json',
      'settings': <String, Object?>{'foreground': '#0451A5'},
    },
    <String, Object?>{
      'scope': 'keyword.flow',
      'settings': <String, Object?>{'foreground': '#AF00DB'},
    },
    <String, Object?>{
      'scope': 'keyword.flow.scss',
      'settings': <String, Object?>{'foreground': '#0000FF'},
    },
    <String, Object?>{
      'scope': 'operator.scss',
      'settings': <String, Object?>{'foreground': '#666666'},
    },
    <String, Object?>{
      'scope': 'operator.sql',
      'settings': <String, Object?>{'foreground': '#778899'},
    },
    <String, Object?>{
      'scope': 'operator.swift',
      'settings': <String, Object?>{'foreground': '#666666'},
    },
    <String, Object?>{
      'scope': 'predefined.sql',
      'settings': <String, Object?>{'foreground': '#C700C7'},
    },
  ],
};

// ---------------------------------------------------------------------------
// `vs_dark`
// ---------------------------------------------------------------------------

const RawTheme _vsDarkTokenTheme = <String, Object?>{
  'name': 'vs-dark',
  'settings': <Object?>[
    <String, Object?>{
      'settings': <String, Object?>{
        'foreground': '#D4D4D4',
        'background': '#1E1E1E',
      },
    },
    <String, Object?>{
      'scope': 'invalid',
      'settings': <String, Object?>{'foreground': '#f44747'},
    },
    <String, Object?>{
      'scope': 'emphasis',
      'settings': <String, Object?>{'fontStyle': 'italic'},
    },
    <String, Object?>{
      'scope': 'strong',
      'settings': <String, Object?>{'fontStyle': 'bold'},
    },
    <String, Object?>{
      'scope': 'variable',
      'settings': <String, Object?>{'foreground': '#74B0DF'},
    },
    <String, Object?>{
      'scope': 'variable.predefined',
      'settings': <String, Object?>{'foreground': '#4864AA'},
    },
    <String, Object?>{
      'scope': 'variable.parameter',
      'settings': <String, Object?>{'foreground': '#9CDCFE'},
    },
    <String, Object?>{
      'scope': 'constant',
      'settings': <String, Object?>{'foreground': '#569CD6'},
    },
    <String, Object?>{
      'scope': 'comment',
      'settings': <String, Object?>{'foreground': '#608B4E'},
    },
    <String, Object?>{
      'scope': 'number',
      'settings': <String, Object?>{'foreground': '#B5CEA8'},
    },
    <String, Object?>{
      'scope': 'number.hex',
      'settings': <String, Object?>{'foreground': '#5BB498'},
    },
    <String, Object?>{
      'scope': 'regexp',
      'settings': <String, Object?>{'foreground': '#B46695'},
    },
    <String, Object?>{
      'scope': 'annotation',
      'settings': <String, Object?>{'foreground': '#cc6666'},
    },
    <String, Object?>{
      'scope': 'type',
      'settings': <String, Object?>{'foreground': '#3DC9B0'},
    },
    <String, Object?>{
      'scope': 'delimiter',
      'settings': <String, Object?>{'foreground': '#DCDCDC'},
    },
    <String, Object?>{
      'scope': 'delimiter.html',
      'settings': <String, Object?>{'foreground': '#808080'},
    },
    <String, Object?>{
      'scope': 'delimiter.xml',
      'settings': <String, Object?>{'foreground': '#808080'},
    },
    <String, Object?>{
      'scope': 'tag',
      'settings': <String, Object?>{'foreground': '#569CD6'},
    },
    <String, Object?>{
      'scope': 'tag.id.pug',
      'settings': <String, Object?>{'foreground': '#4F76AC'},
    },
    <String, Object?>{
      'scope': 'tag.class.pug',
      'settings': <String, Object?>{'foreground': '#4F76AC'},
    },
    <String, Object?>{
      'scope': 'meta.scss',
      'settings': <String, Object?>{'foreground': '#A79873'},
    },
    <String, Object?>{
      'scope': 'meta.tag',
      'settings': <String, Object?>{'foreground': '#CE9178'},
    },
    <String, Object?>{
      'scope': 'metatag',
      'settings': <String, Object?>{'foreground': '#DD6A6F'},
    },
    <String, Object?>{
      'scope': 'metatag.content.html',
      'settings': <String, Object?>{'foreground': '#9CDCFE'},
    },
    <String, Object?>{
      'scope': 'metatag.html',
      'settings': <String, Object?>{'foreground': '#569CD6'},
    },
    <String, Object?>{
      'scope': 'metatag.xml',
      'settings': <String, Object?>{'foreground': '#569CD6'},
    },
    <String, Object?>{
      'scope': 'metatag.php',
      'settings': <String, Object?>{'fontStyle': 'bold'},
    },
    <String, Object?>{
      'scope': 'key',
      'settings': <String, Object?>{'foreground': '#9CDCFE'},
    },
    <String, Object?>{
      'scope': 'string.key.json',
      'settings': <String, Object?>{'foreground': '#9CDCFE'},
    },
    <String, Object?>{
      'scope': 'string.value.json',
      'settings': <String, Object?>{'foreground': '#CE9178'},
    },
    <String, Object?>{
      'scope': 'attribute.name',
      'settings': <String, Object?>{'foreground': '#9CDCFE'},
    },
    <String, Object?>{
      'scope': 'attribute.value',
      'settings': <String, Object?>{'foreground': '#CE9178'},
    },
    <String, Object?>{
      'scope': 'attribute.value.number.css',
      'settings': <String, Object?>{'foreground': '#B5CEA8'},
    },
    <String, Object?>{
      'scope': 'attribute.value.unit.css',
      'settings': <String, Object?>{'foreground': '#B5CEA8'},
    },
    <String, Object?>{
      'scope': 'attribute.value.hex.css',
      'settings': <String, Object?>{'foreground': '#D4D4D4'},
    },
    <String, Object?>{
      'scope': 'string',
      'settings': <String, Object?>{'foreground': '#CE9178'},
    },
    <String, Object?>{
      'scope': 'string.sql',
      'settings': <String, Object?>{'foreground': '#FF0000'},
    },
    <String, Object?>{
      'scope': 'keyword',
      'settings': <String, Object?>{'foreground': '#569CD6'},
    },
    <String, Object?>{
      'scope': 'keyword.flow',
      'settings': <String, Object?>{'foreground': '#C586C0'},
    },
    <String, Object?>{
      'scope': 'keyword.json',
      'settings': <String, Object?>{'foreground': '#CE9178'},
    },
    <String, Object?>{
      'scope': 'keyword.flow.scss',
      'settings': <String, Object?>{'foreground': '#569CD6'},
    },
    <String, Object?>{
      'scope': 'operator.scss',
      'settings': <String, Object?>{'foreground': '#909090'},
    },
    <String, Object?>{
      'scope': 'operator.sql',
      'settings': <String, Object?>{'foreground': '#778899'},
    },
    <String, Object?>{
      'scope': 'operator.swift',
      'settings': <String, Object?>{'foreground': '#909090'},
    },
    <String, Object?>{
      'scope': 'predefined.sql',
      'settings': <String, Object?>{'foreground': '#FF00FF'},
    },
  ],
};