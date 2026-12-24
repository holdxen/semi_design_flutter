// SCSS / LESS document-colors + selection-ranges tests (wave141).
//
// Upstream `vscode-css-languageservice@6.2.14` (the package Monaco 0.57's CSS
// worker drives) exposes both features from the shared facade:
//
//   * `findDocumentColors(document, stylesheet)` +
//     `getColorPresentations(document, stylesheet, color, range)`
//     (`services/cssNavigation.js` + `languageFacts/colors.js`): the AST is
//     walked pre-order and `getColorValue(node)` resolves HexColorValue,
//     color Function and Term-parented Identifier nodes. The same walk runs
//     for CSS / SCSS / LESS, but the SCSS and LESS parsers create the value
//     nodes that hold colors: variable declarations, map entries
//     (`ListEntry.key` identifiers are NOT colors while hex keys are),
//     parameter-default expressions, named arguments, LESS guards, module
//     `with (...)` config values, `@content(...)` args, and the
//     `@media`/`@container`/`@supports` preludes. The port captures those
//     upstream-shaped subtrees (`CssNode.colorOnlyChildren`) and applies
//     upstream's media-feature / attribute-selector / map-key / lookup rules
//     (see `css_colors.dart`).
//
//   * `getSelectionRanges(document, positions, stylesheet)`
//     (`services/cssSelectionRange.js`): per position, walk
//     `findChildAtOffset(offset, true)` to the root, skipping nodes whose
//     range equals their parent's, adding the "inside the braces" step for
//     Declarations. Selection is purely AST-shape dependent; wave141 added
//     the upstream parameter-list `Nodelist` wrapper (SCSS/LESS mixins,
//     functions, `@include ... using (...)`) and the LESS `.mixin` nested
//     name `Identifier`, which brings those constructs to full parity.
//     Remaining constructs are captured as documented parser-shape gaps.
//
// The oracle was captured node by node by
// `tools/capture_scss_less_selection_colors.mjs` into
// `reference/upstream_scss_less_selection_colors_reference.json`
// (wave153: all 217 color cases and all 62 selection cases are `covered:true`
// parity). Wave148 closed the contained parser-shape deviations: value
// operators (declarations, `@return`, `calc(...)`), stylesheet/`@import`
// ends, `@extend` targets, keyframes keyword and percentage selector,
// ID-selector name, SCSS selector interpolation chain, attribute-selector
// value expressions, `@at-root`, CSS media range/nested/`@container` colors
// and media keyword gaps, nested property / detached ruleset body ranges,
// LESS plugin literal and media variable prelude nodes. Wave150 closed the
// remaining ten selection and seven color parser-shape deviations: SCSS map
// list `ListEntry`/`BinaryExpression` wrappers and `@if`/`@else` control
// statements, SCSS/LESS `@media` prelude AST, LESS namespace chains,
// detached-ruleset `@d()` mixin references, guards, lookups, SCSS function
// parameter defaults / named-argument wrappers, `css_map_like`
// colon-in-parentheses recovery, and invalid attribute-selector hash
// (`#GGG`/`#12`) recovery. Dart never runs Node; every expectation here is
// committed test data.
//
// Wave153 adds six selection fixtures for the exotic forms: SCSS
// `@at-root` interpolation / selector lists, LESS selector-level guard
// conditions (`when` with comma / `and` / `not`), SCSS module preludes
// (`as`, `with (...)`, `show`/`hide`) and `@include module.mixin` arguments.
// The parser now attaches those upstream AST nodes (module configuration
// expressions, selector-level `LessGuard`, mixin-reference `Module`, at-root
// selector lists/interpolations) instead of keeping them in
// `colorOnlyChildren`.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'css_test_support.dart';

const String _referencePath =
    'test/monaco/languages/css/reference/'
    'upstream_scss_less_selection_colors_reference.json';

Map<String, dynamic> _loadReference() {
  final File file = File(_referencePath);
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

List<Map<String, dynamic>> _cases(Map<String, dynamic> reference, String key) {
  return (reference[key] as List<dynamic>).cast<Map<String, dynamic>>();
}

CssLanguageService _service(String language) =>
    CssLanguageService(languageId: language);

String _numSig(num value) => value.toDouble().toStringAsFixed(9);

/// Expected color list (captured JSON shape) as a comparable signature.
String _expectedColorSignature(List<dynamic> colors) {
  return colors.map((dynamic c) {
    final Map<String, dynamic> info = c as Map<String, dynamic>;
    final List<dynamic> range = info['range'] as List<dynamic>;
    final Map<String, dynamic> color = info['color'] as Map<String, dynamic>;
    return '${range.join(':')} '
        '${_numSig(color['red'] as num)},'
        '${_numSig(color['green'] as num)},'
        '${_numSig(color['blue'] as num)},'
        '${_numSig(color['alpha'] as num)}';
  }).join(' | ');
}

/// Port color list as the same signature.
String _actualColorSignature(List<CssColorInformation> colors) {
  return colors.map((CssColorInformation info) {
    return '${rangeList(info.range).join(':')} '
        '${_numSig(info.color.red)},'
        '${_numSig(info.color.green)},'
        '${_numSig(info.color.blue)},'
        '${_numSig(info.color.alpha)}';
  }).join(' | ');
}

/// Compares the port's colors against captured entries channel-by-channel
/// (tolerance 1e-12) and the presentations structurally.
void _expectColorsMatch(
  List<CssColorInformation> actual,
  List<dynamic> expected, {
  required String reason,
}) {
  expect(actual, hasLength(expected.length), reason: '$reason count');
  for (int i = 0; i < expected.length; i++) {
    final Map<String, dynamic> entry = expected[i] as Map<String, dynamic>;
    final CssColorInformation info = actual[i];
    expectJsonEquals(
      rangeList(info.range),
      entry['range'],
      reason: '$reason[$i].range',
    );
    final Map<String, dynamic> channels =
        entry['color'] as Map<String, dynamic>;
    expect(
      info.color.red,
      closeTo((channels['red'] as num).toDouble(), 1e-12),
      reason: '$reason[$i].red',
    );
    expect(
      info.color.green,
      closeTo((channels['green'] as num).toDouble(), 1e-12),
      reason: '$reason[$i].green',
    );
    expect(
      info.color.blue,
      closeTo((channels['blue'] as num).toDouble(), 1e-12),
      reason: '$reason[$i].blue',
    );
    expect(
      info.color.alpha,
      closeTo((channels['alpha'] as num).toDouble(), 1e-12),
      reason: '$reason[$i].alpha',
    );
    final List<CssColorPresentation> presentations = _service(
      'css',
    ).colorPresentations(info.color, info.range);
    expectJsonEquals(
      <Map<String, dynamic>>[
        for (final CssColorPresentation p in presentations)
          <String, dynamic>{
            'label': p.label,
            'textEdit': <String, dynamic>{
              'range': rangeList(p.textEdit.range),
              'newText': p.textEdit.newText,
            },
          },
      ],
      entry['presentations'],
      reason: '$reason[$i].presentations',
    );
  }
}

List<List<List<int>>> _portSelectionChains(
  String language,
  String text,
  List<dynamic> positions,
) {
  final CssLanguageService service = _service(language);
  final List<CssSelectionRange> ranges = service.selectionRanges(text, <Position>[
    for (final dynamic p in positions)
      Position((p as List<dynamic>)[0] as int, p[1] as int),
  ]);
  return <List<List<int>>>[
    for (final CssSelectionRange range in ranges) selectionChainToJson(range),
  ];
}

void main() {
  final Map<String, dynamic> reference = _loadReference();
  final List<Map<String, dynamic>> colorCases = _cases(
    reference,
    'colorCases',
  );
  final List<Map<String, dynamic>> selectionCases = _cases(
    reference,
    'selectionCases',
  );

  group('upstream SCSS/LESS colors parity', () {
    for (final Map<String, dynamic> entry in colorCases) {
      if (entry['covered'] != true) continue;
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      test('$language $name', () {
        final CssLanguageService service = _service(language);
        final List<CssColorInformation> actual = service.documentColors(text);
        _expectColorsMatch(
          actual,
          entry['colors'] as List<dynamic>,
          reason: 'colors/$language/$name',
        );
        // Same document, explicit parse result path: colors are a pure
        // function of the parsed AST.
        _expectColorsMatch(
          service.documentColors(text, parsed: service.parse(text)),
          entry['colors'] as List<dynamic>,
          reason: 'colors/$language/$name/parsed',
        );
      });
    }
  });

  group('documented color deviations (port still differs from upstream)', () {
    for (final Map<String, dynamic> entry in colorCases) {
      if (entry['covered'] == true) continue;
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      final String note = entry['note'] as String? ?? '';
      test('$language $name', () {
        expect(
          note,
          isNotEmpty,
          reason: 'uncovered color cases must document the deviation',
        );
        final List<CssColorInformation> actual = _service(
          language,
        ).documentColors(text);
        expect(
          _actualColorSignature(actual),
          isNot(_expectedColorSignature(entry['colors'] as List<dynamic>)),
          reason:
              'The port now matches upstream for this fixture: promote it to '
              'covered:true in tools/capture_scss_less_selection_colors.mjs, '
              'regenerate the reference and move it to the parity group.\n'
              'Recorded deviation: $note',
        );
      });
    }
  });

  group('upstream SCSS/LESS selection parity', () {
    for (final Map<String, dynamic> entry in selectionCases) {
      if (entry['covered'] != true) continue;
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      test('$language $name', () {
        final List<List<List<int>>> actual = _portSelectionChains(
          language,
          text,
          entry['positions'] as List<dynamic>,
        );
        expectJsonEquals(
          actual,
          entry['chains'],
          reason: 'selection/$language/$name',
        );
      });
    }
  });

  group('documented selection deviations (port still differs from upstream)', () {
    for (final Map<String, dynamic> entry in selectionCases) {
      if (entry['covered'] == true) continue;
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      final String note = entry['note'] as String? ?? '';
      test('$language $name', () {
        expect(
          note,
          isNotEmpty,
          reason: 'uncovered selection cases must document the deviation',
        );
        final List<List<List<int>>> actual = _portSelectionChains(
          language,
          text,
          entry['positions'] as List<dynamic>,
        );
        expect(
          jsonEncode(actual),
          isNot(jsonEncode(entry['chains'])),
          reason:
              'The port now matches upstream for this fixture: promote it to '
              'covered:true in tools/capture_scss_less_selection_colors.mjs, '
              'regenerate the reference and move it to the parity group.\n'
              'Recorded deviation: $note',
        );
      });
    }
  });

  group('direct SCSS/LESS color rules (upstream-derived)', () {
    test('SCSS map keys: named identifiers skipped, hex keys reported', () {
      const String text = r'$m: (red: 1, #fff: 2, blue: #000);';
      final List<CssColorInformation> colors = _service(
        'scss',
      ).documentColors(text);
      final List<String> rendered = <String>[
        for (final CssColorInformation c in colors)
          text.substring(
            c.range.startColumn - 1,
            c.range.endColumn - 1,
          ),
      ];
      expect(rendered, <String>['#fff', '#000']);
    });

    test('SCSS map key with an operator: key identifiers are skipped', () {
      const String text = r'$m: (red + blue: 1);';
      expect(_service('scss').documentColors(text), isEmpty);
    });

    test('SCSS parenthesized key inside a map key is reported', () {
      const String text = r'$m: ((red): 1);';
      final List<CssColorInformation> colors = _service(
        'scss',
      ).documentColors(text);
      expect(colors, hasLength(1));
      expect(
        text.substring(colors.single.range.startColumn - 1, colors.single.range.endColumn - 1),
        'red',
      );
    });

    test('LESS guard condition named colors are reported', () {
      const String text =
          '.mixin(@a) when (@a = red) { color: blue; }\n';
      final List<CssColorInformation> colors = _service(
        'less',
      ).documentColors(text);
      final List<String> rendered = <String>[
        for (final CssColorInformation c in colors)
          text.substring(c.range.startColumn - 1, c.range.endColumn - 1),
      ];
      expect(rendered, <String>['red', 'blue']);
    });

    test('LESS lookup identifier is not a color', () {
      const String text = r'@map: { red: #fff; };' '\n' r'.a { color: @map[red]; }';
      final List<CssColorInformation> colors = _service(
        'less',
      ).documentColors(text);
      expect(colors, hasLength(1));
      expect(
        text.substring(colors.single.range.startColumn - 1, colors.single.range.endColumn - 1),
        '#fff',
      );
    });

    test('SCSS module with(...) config values and @content(...) args', () {
      const String moduleText =
          r'@use "sass:color" with ($primary: red, $accent: #fff);';
      expect(
        _service('scss').documentColors(moduleText),
        hasLength(2),
      );
      expect(
        _service('scss').documentColors(r'@mixin m { @content(red); }'),
        hasLength(1),
      );
    });

    test('SCSS named argument values are reported (mixin/function calls)', () {
      const String includeText =
          r'@mixin foo($a: red) { color: $a; }' '\n' r'@include foo($a: green);';
      final CssLanguageService includeService = _service('scss');
      final CssTextDocument includeDoc = includeService.parse(includeText).document;
      final List<CssColorInformation> colors = includeService
          .documentColors(includeText);
      String slice(CssColorInformation c) => includeText.substring(
        includeDoc.offsetAt(Position(c.range.startLineNumber, c.range.startColumn)),
        includeDoc.offsetAt(Position(c.range.endLineNumber, c.range.endColumn)),
      );
      expect(colors.map(slice).toList(), <String>['red', 'green']);
      const String callText = r'@function f($a: red) { @return $a; }' '\n' r'.x { color: f($a: green); }';
      expect(_service('scss').documentColors(callText), hasLength(2));
    });

    test('media feature: direct identifiers skipped; hex/function/nested reported', () {
      const String text =
          '@media (color: red) { .a { color: blue; } }\n'
          '@media (color: #fff) { .b { color: blue; } }\n'
          '@media (color: rgb(1, 2, 3)) { .c { color: blue; } }\n'
          '@media (color: (red)) { .d { color: blue; } }\n'
          '@media (color: rgb(red, 0, 0)) { .e { color: blue; } }\n';
      final CssLanguageService service = _service('scss');
      final CssTextDocument document = service.parse(text).document;
      final List<CssColorInformation> colors = service.documentColors(text);
      String slice(CssColorInformation c) => text.substring(
        document.offsetAt(
          Position(c.range.startLineNumber, c.range.startColumn),
        ),
        document.offsetAt(Position(c.range.endLineNumber, c.range.endColumn)),
      );
      // Upstream order: body blue; feature #fff + body; feature rgb + body;
      // nested `(red)` value + body; function argument red + body. The direct
      // identifier in `@media (color: red)` is not a color.
      expect(colors.map(slice).toList(), <String>[
        'blue',
        '#fff',
        'blue',
        'rgb(1, 2, 3)',
        'blue',
        'red',
        'blue',
        'red',
        'blue',
      ]);
    });

    test('attribute selector: unquoted values are colors, quoted are not', () {
      for (final String language in <String>['scss', 'less', 'css']) {
        expect(
          _service(language).documentColors('[href=red] { color: blue; }'),
          hasLength(2),
          reason: '$language unquoted named attribute value',
        );
        expect(
          _service(language).documentColors('[href="red"] { color: blue; }'),
          hasLength(1),
          reason: '$language quoted attribute value',
        );
        expect(
          _service(language).documentColors('[href=#fff] { color: blue; }'),
          hasLength(2),
          reason: '$language hex attribute value',
        );
        expect(
          _service(language).documentColors(
            '[href=rgb(1, 2, 3)] { color: blue; }',
          ),
          hasLength(2),
          reason: '$language function attribute value',
        );
        expect(
          _service(language).documentColors('[href=none] { color: blue; }'),
          hasLength(1),
          reason: '$language none is not a color',
        );
      }
    });

    test('selection: SCSS parameter list is an upstream Nodelist step', () {
      const String text = '@mixin foo(\$a, \$b: 2px) {\n  color: \$a;\n}\n';
      final CssSelectionRange range = _service('scss')
          .selectionRanges(text, const <Position>[Position(1, 13)])
          .single;
      expect(range.chain.map(rangeList).toList(), <List<int>>[
        <int>[1, 12, 1, 14], // `$a`
        <int>[1, 12, 1, 23], // Nodelist: `$a, $b: 2px`
        <int>[1, 1, 3, 2], // mixin declaration
      ]);
    });

    test('selection: LESS `.mixin` carries an inner name identifier', () {
      const String text = '.mixin(\$a) {\n  color: \$a;\n}\n';
      final CssSelectionRange range = _service('less')
          .selectionRanges(text, const <Position>[Position(1, 3)])
          .single;
      expect(range.chain.map(rangeList).toList(), <List<int>>[
        <int>[1, 2, 1, 7], // inner Identifier `mixin`
        <int>[1, 1, 1, 7], // outer Identifier `.mixin`
        <int>[1, 1, 3, 2], // mixin declaration
      ]);
    });
  });

  group('reference bookkeeping', () {
    test('every case is classified as covered or a documented deviation', () {
      expect(colorCases, isNotEmpty);
      expect(selectionCases, isNotEmpty);
      for (final Map<String, dynamic> entry in <Map<String, dynamic>>[
        ...colorCases,
        ...selectionCases,
      ]) {
        expect(entry['covered'], isA<bool>(), reason: '${entry['name']}');
        expect(
          entry['language'],
          anyOf('css', 'scss', 'less'),
          reason: '${entry['name']}',
        );
        expect(
          (entry['text'] as String),
          isNotEmpty,
          reason: '${entry['name']}',
        );
        if (entry['covered'] == false) {
          expect(
            (entry['note'] as String? ?? '').trim(),
            isNotEmpty,
            reason: '${entry['name']} needs a deviation note',
          );
        } else {
          expect(
            entry.containsKey('note'),
            isFalse,
            reason: '${entry['name']}',
          );
        }
      }
      expect(
        colorCases.where((Map<String, dynamic> c) => c['covered'] == true),
        hasLength(greaterThanOrEqualTo(217)),
      );
      expect(
        selectionCases.where((Map<String, dynamic> c) => c['covered'] == true),
        hasLength(greaterThanOrEqualTo(56)),
      );
      // Wave150 closed every documented parser-shape deviation: the
      // `covered:false` groups remain as the escape hatch for future gaps,
      // and the reference must not quietly keep any uncovered case.
      expect(
        colorCases.where((Map<String, dynamic> c) => c['covered'] == false),
        isEmpty,
      );
      expect(
        selectionCases.where((Map<String, dynamic> c) => c['covered'] == false),
        isEmpty,
      );
      // CSS sanity + SCSS + LESS are all represented in both captures.
      for (final String language in <String>['css', 'scss', 'less']) {
        expect(
          colorCases.where(
            (Map<String, dynamic> c) => c['language'] == language,
          ),
          isNotEmpty,
          reason: 'color cases missing $language',
        );
        expect(
          selectionCases.where(
            (Map<String, dynamic> c) => c['language'] == language,
          ),
          isNotEmpty,
          reason: 'selection cases missing $language',
        );
      }
      // Selection cases always carry one chain per queried position.
      for (final Map<String, dynamic> entry in selectionCases) {
        expect(
          (entry['chains'] as List<dynamic>).length,
          (entry['positions'] as List<dynamic>).length,
          reason: '${entry['name']} positions/chains mismatch',
        );
      }
    });

    test('the reference records the upstream service used', () {
      final Map<String, dynamic> meta =
          reference['meta'] as Map<String, dynamic>;
      expect(meta['cssLanguageServiceVersion'], '6.2.14');
      expect(meta['api'] as String, contains('getSCSSLanguageService'));
      expect(meta['api'] as String, contains('getLESSLanguageService'));
      expect(meta['api'] as String, contains('findDocumentColors'));
      expect(meta['api'] as String, contains('getColorPresentations'));
      expect(meta['api'] as String, contains('getSelectionRanges'));
      expect(
        meta['captureScript'] as String,
        endsWith('capture_scss_less_selection_colors.mjs'),
      );
      expect(meta['notes'] as List<dynamic>, isNotEmpty);
    });
  });
}
