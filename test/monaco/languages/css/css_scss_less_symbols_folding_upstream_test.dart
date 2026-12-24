// SCSS / LESS document-symbols + folding-ranges tests (wave140).
//
// Upstream `vscode-css-languageservice@6.2.14` (the package Monaco 0.57's CSS
// worker drives) builds all three services from the same facade in
// `lib/umd/cssLanguageService.js`:
//
//   * `findDocumentSymbols2(document, stylesheet)` ->
//     `services/cssNavigation.js` `findDocumentSymbols` (hierarchical);
//   * `findDocumentSymbols(document, stylesheet)` ->
//     `findSymbolInformations` (flat worker shape);
//   * `getFoldingRanges(document, context)` -> `services/cssFolding.js`.
//
// The language-specific parser is the only difference between CSS / SCSS /
// LESS symbols:
//
//   * RuleSet selectors -> Class (5); variable declarations -> Variable (13)
//     (`$name` / `@name`); mixin declarations -> Method (6); function
//     declarations -> Function (12); `@keyframes <name>` / `@font-face` ->
//     Class (5); `@media <list>` -> Module (2); SCSS `@at-root` is parsed as a
//     RuleSet upstream and becomes a Class symbol with the block as children;
//   * context decides whether `@font-face` / `@keyframes` are symbol nodes
//     (CSS/LESS inside a ruleset are UnknownAtRule; SCSS allows both; LESS
//     allows `@keyframes` there but only a mixin body gets `@font-face`);
//   * keyframe selectors (`from`/`to`/`50%`) are KeyframeSelector nodes, not
//     RuleSets, so they produce no child symbols; SCSS/LESS variables inside a
//     keyframes body attach to the keyframes symbol.
//
// Folding uses the SCSS/LESS scanners: braces plus the SCSS `#{` interpolation
// token, block comments, `#region`/`#endregion` in block comments, and (SCSS/
// LESS only) `// #region` / `// #endregion` line comments.
//
// The oracle is captured from node by
// `tools/capture_scss_less_symbols_folding.mjs` into
// `reference/upstream_scss_less_symbols_folding_reference.json` (52 symbol
// cases, all covered parity; 30 folding cases, all covered). Wave151 closed
// the three wave140 parser-level deviations by porting upstream keyframes
// identifier parsing + missing-identifier recovery: SCSS `@keyframes
// #{$name}` identifier interpolation, `@keyframes;` resync spanning the
// following ruleset, and CSS `@keyframes { ... }` ending at the first keyframe
// selector's `}`. No documented symbol/folding deviations remain. Dart never
// runs Node; every expectation here is committed test data.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'css_test_support.dart';

const String _referencePath =
    'test/monaco/languages/css/reference/'
    'upstream_scss_less_symbols_folding_reference.json';

Map<String, dynamic> _loadReference() {
  final File file = File(_referencePath);
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

List<Map<String, dynamic>> _symbolCases(Map<String, dynamic> reference) {
  return (reference['symbolCases'] as List<dynamic>)
      .cast<Map<String, dynamic>>();
}

List<Map<String, dynamic>> _foldingCases(Map<String, dynamic> reference) {
  return (reference['foldingCases'] as List<dynamic>)
      .cast<Map<String, dynamic>>();
}

CssLanguageService _service(String language) =>
    CssLanguageService(languageId: language);

List<Map<String, dynamic>> _portHierarchical(String language, String text) {
  return _service(language)
      .documentSymbols(text)
      .map(symbolToJson)
      .toList();
}

List<Map<String, dynamic>> _portFlat(String language, String text) {
  return _service(language)
      .symbolInformations(text)
      .map(flatSymbolToJson)
      .toList();
}

List<Map<String, dynamic>> _portFolding(
  String language,
  String text,
  int? rangeLimit,
) {
  return _service(language)
      .foldingRanges(text, rangeLimit: rangeLimit)
      .map(foldingRangeToJson)
      .toList();
}

void main() {
  final Map<String, dynamic> reference = _loadReference();
  final List<Map<String, dynamic>> symbolCases = _symbolCases(reference);
  final List<Map<String, dynamic>> foldingCases = _foldingCases(reference);

  group('upstream SCSS/LESS symbols parity', () {
    for (final Map<String, dynamic> entry in symbolCases) {
      if (entry['covered'] != true) continue;
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      test('$language $name', () {
        expectJsonEquals(
          _portHierarchical(language, text),
          entry['hierarchical'],
          reason: 'symbols/$language/$name/hierarchical',
        );
        expectJsonEquals(
          _portFlat(language, text),
          entry['flat'],
          reason: 'symbols/$language/$name/flat',
        );
      });
    }
  });

  group('upstream SCSS/LESS folding parity', () {
    for (final Map<String, dynamic> entry in foldingCases) {
      if (entry['covered'] != true) continue;
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      final int? rangeLimit = entry['rangeLimit'] as int?;
      test('$language $name', () {
        expectJsonEquals(
          _portFolding(language, text, rangeLimit),
          entry['ranges'],
          reason: 'folding/$language/$name',
        );
      });
    }
  });

  group('documented deviations (none remain after wave151)', () {
    for (final Map<String, dynamic> entry in symbolCases) {
      if (entry['covered'] == true) continue;
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      final String note = entry['note'] as String? ?? '';
      test('$language $name', () {
        expect(
          note,
          isNotEmpty,
          reason: 'uncovered symbol cases must document the deviation',
        );
        final String actual = jsonEncode(<String, Object?>{
          'hierarchical': _portHierarchical(language, text),
          'flat': _portFlat(language, text),
        });
        final String expected = jsonEncode(<String, Object?>{
          'hierarchical': entry['hierarchical'],
          'flat': entry['flat'],
        });
        expect(
          actual,
          isNot(expected),
          reason:
              'The port now matches upstream for this fixture: promote it to '
              'covered:true in tools/capture_scss_less_symbols_folding.mjs, '
              'regenerate the reference and move it to the parity group.\n'
              'Recorded deviation: $note',
        );
      });
    }
    for (final Map<String, dynamic> entry in foldingCases) {
      if (entry['covered'] == true) continue;
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      final int? rangeLimit = entry['rangeLimit'] as int?;
      final String note = entry['note'] as String? ?? '';
      test('folding $language $name', () {
        expect(
          note,
          isNotEmpty,
          reason: 'uncovered folding cases must document the deviation',
        );
        expect(
          jsonEncode(_portFolding(language, text, rangeLimit)),
          isNot(jsonEncode(entry['ranges'])),
          reason:
              'The port now matches upstream for this fixture: promote it to '
              'covered:true and move it to the parity group.\n'
              'Recorded deviation: $note',
        );
      });
    }
  });

  group('reference bookkeeping', () {
    test('every case is classified as covered or a documented deviation', () {
      expect(symbolCases, isNotEmpty);
      expect(foldingCases, isNotEmpty);
      for (final Map<String, dynamic> entry in <Map<String, dynamic>>[
        ...symbolCases,
        ...foldingCases,
      ]) {
        expect(entry['covered'], isA<bool>(), reason: '${entry['name']}');
        expect(
          entry['language'],
          anyOf('css', 'scss', 'less'),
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
        symbolCases.where((Map<String, dynamic> c) => c['covered'] == true),
        hasLength(greaterThanOrEqualTo(52)),
      );
      expect(
        foldingCases.where((Map<String, dynamic> c) => c['covered'] == true),
        hasLength(greaterThanOrEqualTo(30)),
      );
      // Wave151 promoted the last three keyframes symbol deviations; all
      // captured symbol/folding cases are exact-parity expectations now.
      expect(
        symbolCases.where((Map<String, dynamic> c) => c['covered'] != true),
        isEmpty,
      );
      // CSS sanity + SCSS + LESS are all represented in both captures.
      for (final String language in <String>['css', 'scss', 'less']) {
        expect(
          symbolCases.where((Map<String, dynamic> c) => c['language'] == language),
          isNotEmpty,
          reason: 'symbol cases missing $language',
        );
        expect(
          foldingCases.where((Map<String, dynamic> c) => c['language'] == language),
          isNotEmpty,
          reason: 'folding cases missing $language',
        );
      }
    });

    test('the reference records the upstream service used', () {
      final Map<String, dynamic> meta =
          reference['meta'] as Map<String, dynamic>;
      expect(meta['cssLanguageServiceVersion'], '6.2.14');
      expect(meta['api'] as String, contains('getSCSSLanguageService'));
      expect(meta['api'] as String, contains('getLESSLanguageService'));
      expect(meta['api'] as String, contains('findDocumentSymbols2'));
      expect(meta['api'] as String, contains('getFoldingRanges'));
      expect(
        meta['captureScript'] as String,
        endsWith('capture_scss_less_symbols_folding.mjs'),
      );
      expect(meta['notes'] as List<dynamic>, isNotEmpty);
    });
  });

  group('SCSS symbols behaviour', () {
    test('variables, mixins and functions use upstream kinds and ranges', () {
      const String text = '\$color: red;\n'
          '@mixin pad(\$x: 1px) {\n'
          '  \$inner: \$x;\n'
          '  padding: \$x;\n'
          '}\n'
          '@function twice(\$n) {\n'
          '  @return \$n * 2;\n'
          '}\n';
      final List<CssDocumentSymbol> symbols =
          _service('scss').documentSymbols(text);
      expect(
        symbols.map((CssDocumentSymbol s) => s.name),
        <String>['\$color', 'pad', 'twice'],
      );
      expect(
        symbols.map((CssDocumentSymbol s) => s.kind),
        <CssSymbolKind>[
          CssSymbolKind.variable,
          CssSymbolKind.method,
          CssSymbolKind.function,
        ],
      );
      final CssDocumentSymbol pad = symbols[1];
      expect(pad.selectionRange, hasRange(2, 8, 2, 11));
      expect(pad.children.map((CssDocumentSymbol s) => s.name), <String>[
        '\$inner',
      ]);
      expect(symbols[2].selectionRange, hasRange(6, 11, 6, 16));
    });

    test('keyframe selectors are not symbols; variables attach to keyframes',
        () {
      const String text = '@keyframes fade {\n'
          '  \$start: 0;\n'
          '  from {\n'
          '    \$inner: 1;\n'
          '    opacity: \$start;\n'
          '  }\n'
          '  50% { opacity: 0.5; }\n'
          '  to { opacity: 1; }\n'
          '}\n';
      final CssLanguageService service = _service('scss');
      final List<CssDocumentSymbol> symbols = service.documentSymbols(text);
      expect(symbols, hasLength(1));
      final CssDocumentSymbol keyframes = symbols.single;
      expect(keyframes.name, '@keyframes fade');
      expect(keyframes.kind, CssSymbolKind.classKind);
      expect(keyframes.range, hasRange(1, 1, 9, 2));
      expect(
        keyframes.children.map((CssDocumentSymbol s) => s.name),
        <String>['\$start', '\$inner'],
      );
      // Flat output has the same entries in pre-order (no from/50%/to rows).
      expect(
        service
            .symbolInformations(text)
            .map((CssSymbolInformation s) => s.name),
        <String>['@keyframes fade', '\$start', '\$inner'],
      );
    });

    test('SCSS keyframes identifiers include interpolation pieces', () {
      // Upstream `SCSSParser._parseKeyframeIdent` -> `_parseIdent`: the
      // identifier is the contiguous run of Ident / `#{...}` pieces, so the
      // whole `#{$a}-#{$b}` (or `spin-#{$name}`) is the symbol name suffix and
      // selection range. `$a` / `$b` do not leak out of the identifier as
      // body variables or extra symbols.
      const String text = '\$a: x; \$b: y;\n'
          '@keyframes #{\$a}-#{\$b} {\n'
          '  from { opacity: 0; }\n'
          '}\n'
          '@keyframes spin-#{\$a} {\n'
          '  from { opacity: 0; }\n'
          '}\n';
      final CssLanguageService service = _service('scss');
      final List<CssDocumentSymbol> symbols = service.documentSymbols(text);
      expect(
        symbols.map((CssDocumentSymbol s) => s.name),
        <String>[
          '\$a',
          '\$b',
          '@keyframes #{\$a}-#{\$b}',
          '@keyframes spin-#{\$a}',
        ],
      );
      final List<CssDocumentSymbol> keyframes =
          symbols.where((CssDocumentSymbol s) => s.name.startsWith('@keyframes')).toList();
      expect(keyframes[0].range, hasRange(2, 1, 4, 2));
      expect(keyframes[0].selectionRange, hasRange(2, 12, 2, 23));
      expect(keyframes[0].children, isEmpty);
      expect(keyframes[1].range, hasRange(5, 1, 7, 2));
      expect(keyframes[1].selectionRange, hasRange(5, 12, 5, 22));
      expect(keyframes[1].children, isEmpty);
      // Flat output has the same identifier name (no interpolation split).
      expect(
        service
            .symbolInformations(text)
            .map((CssSymbolInformation s) => s.name),
        <String>[
          '\$a',
          '\$b',
          '@keyframes #{\$a}-#{\$b}',
          '@keyframes spin-#{\$a}',
        ],
      );
    });

    test('missing keyframes identifier resyncs to the first closing brace', () {
      // Upstream `_parseKeyframe`: a missing `_parseKeyframeIdent` finishes
      // with `css-identifierexpected` and resyncs `[CurlyR]` token-by-token
      // (no brace nesting), consuming the first `}`. The range spans whatever
      // follows up to that `}`; the stylesheet then continues after it.
      for (final String language in <String>['scss', 'less']) {
        final List<CssDocumentSymbol> symbols = _service(language)
            .documentSymbols('@keyframes;\n.b { color: red; }\n'
                '.c { color: blue; }\n');
        expect(
          symbols.map((CssDocumentSymbol s) => s.name),
          <String>['@keyframes ', '.c'],
          reason: language,
        );
        // The `;` and `.b { ... }` are scanned over and `.b`'s `}` consumed.
        expect(symbols.first.range, hasRange(1, 1, 2, 19), reason: language);
        expect(
          symbols.first.selectionRange,
          hasRange(1, 1, 1, 1),
          reason: language,
        );
        expect(symbols.first.children, isEmpty, reason: language);
        expect(symbols[1].range, hasRange(3, 1, 3, 20), reason: language);
      }
      // CSS `@keyframes { ... }`: the first `}` is the `from` keyframe
      // selector's closing brace, so the node ends there. The outer `}` is
      // recovered as a stray stylesheet token and `to { ... }` / `.c` parse
      // as top-level rulesets afterwards.
      final List<CssDocumentSymbol> css = _service('css').documentSymbols(
        '@keyframes {\n'
        '  from { opacity: 0; }\n'
        '  to { opacity: 1; }\n'
        '}\n'
        '.c { color: red; }\n',
      );
      expect(
        css.map((CssDocumentSymbol s) => s.name),
        <String>['@keyframes ', 'to', '.c'],
      );
      expect(css.first.range, hasRange(1, 1, 2, 23));
      expect(css.first.selectionRange, hasRange(1, 1, 1, 1));
      expect(css[1].range, hasRange(3, 3, 3, 21));
      expect(css[1].selectionRange, hasRange(3, 3, 3, 5));
      expect(css[2].range, hasRange(5, 1, 5, 19));
    });

    test('media name excludes outer comments and keeps the query text', () {
      const String text = '@media /*x*/ screen and (min-width: \$x) {\n'
          '  .a { color: red; }\n'
          '}\n'
          '@media /*only*/ {\n  .b { color: red; }\n}\n';
      final List<CssDocumentSymbol> symbols =
          _service('scss').documentSymbols(text);
      expect(symbols.map((CssDocumentSymbol s) => s.name), <String>[
        '@media screen and (min-width: \$x)',
        '@media ',
      ]);
      expect(symbols.first.selectionRange, hasRange(1, 14, 1, 40));
      // Empty prelude -> zero-width selection at the opening `{`.
      expect(symbols[1].selectionRange, hasRange(4, 17, 4, 17));
      expect(symbols[1].children.single.name, '.b');
    });

    test('@at-root query is part of the selector-like symbol name', () {
      const String text = '@at-root (without: media) {\n'
          '  .b { color: red; }\n'
          '}\n';
      final List<CssDocumentSymbol> symbols =
          _service('scss').documentSymbols(text);
      expect(symbols, hasLength(1));
      final CssDocumentSymbol atRoot = symbols.single;
      expect(atRoot.name, '@at-root (without: media)');
      expect(atRoot.kind, CssSymbolKind.classKind);
      expect(atRoot.range, hasRange(1, 1, 3, 2));
      expect(atRoot.selectionRange, hasRange(1, 1, 1, 26));
      expect(atRoot.children.single.name, '.b');
    });

    test('non-symbol at-rules expose nested rules at their body level', () {
      const String text = '@if \$cond {\n'
          '  .a { color: red; }\n'
          '  \$v: 1;\n'
          '}\n'
          '@supports (display: grid) {\n'
          '  @layer base {\n'
          '    .b { display: grid; }\n'
          '  }\n'
          '}\n';
      final List<CssDocumentSymbol> symbols =
          _service('scss').documentSymbols(text);
      expect(symbols.map((CssDocumentSymbol s) => s.name), <String>[
        '.a',
        '\$v',
        '.b',
      ]);
      expect(symbols.every((CssDocumentSymbol s) => s.children.isEmpty), isTrue);
    });
  });

  group('LESS symbols behaviour', () {
    test('lookup variable names and selection stop before the final bracket',
        () {
      const String text = '@map[a]: 1;\n@map[a][b]: 2;\n';
      final CssLanguageService service = _service('less');
      final List<CssDocumentSymbol> symbols = service.documentSymbols(text);
      expect(
        symbols.map((CssDocumentSymbol s) => s.name),
        <String>['@map[a', '@map[a][b'],
      );
      expect(symbols[0].range, hasRange(1, 1, 1, 11));
      expect(symbols[0].selectionRange, hasRange(1, 1, 1, 7));
      expect(symbols[1].range, hasRange(2, 1, 2, 14));
      expect(symbols[1].selectionRange, hasRange(2, 1, 2, 10));
      // Flat entries use the same truncated name and full declaration range.
      final List<CssSymbolInformation> flat = service.symbolInformations(text);
      expect(
        flat.map((CssSymbolInformation s) => s.name),
        <String>['@map[a', '@map[a][b'],
      );
      expect(flat[0].range, hasRange(1, 1, 1, 11));
    });

    test('detached ruleset variable has no children; inner variables are top-level',
        () {
      const String text = '@detached: {\n'
          '  color: red;\n'
          '  @inside: 1;\n'
          '};\n'
          '@after: 2;\n';
      final List<CssDocumentSymbol> symbols =
          _service('less').documentSymbols(text);
      expect(
        symbols.map((CssDocumentSymbol s) => s.name),
        <String>['@detached', '@inside', '@after'],
      );
      expect(symbols.every((CssDocumentSymbol s) => s.children.isEmpty), isTrue);
      expect(symbols[0].kind, CssSymbolKind.variable);
      expect(symbols[0].range, hasRange(1, 1, 4, 2));
    });

    test('namespace, nested and guarded mixins are Method symbols', () {
      const String text = '#ns {\n'
          '  .m(@x) { width: @x; }\n'
          '}\n'
          '.outer {\n'
          '  .inner(@y) { height: @y; }\n'
          '}\n'
          '.m(@a) when (@a > 0) {\n'
          '  color: @a;\n'
          '}\n';
      final List<CssDocumentSymbol> symbols =
          _service('less').documentSymbols(text);
      expect(symbols.map((CssDocumentSymbol s) => s.name), <String>[
        '#ns',
        '.outer',
        '.m',
      ]);
      expect(symbols[0].children.single.name, '.m');
      expect(symbols[0].children.single.kind, CssSymbolKind.method);
      expect(symbols[0].children.single.selectionRange, hasRange(2, 3, 2, 5));
      expect(symbols[1].children.single.name, '.inner');
      expect(symbols[1].children.single.kind, CssSymbolKind.method);
      expect(symbols[2].kind, CssSymbolKind.method);
      expect(symbols[2].selectionRange, hasRange(7, 1, 7, 3));
    });

    test('nested @font-face is not a symbol but @keyframes is', () {
      const String text = '.x {\n'
          '  @media screen { @keyframes fade { from { opacity: 0; } } }\n'
          '  @supports (display: grid) { .s { display: grid; } }\n'
          '  @font-face { font-family: F; }\n'
          '  @keyframes outer { from { opacity: 0; } }\n'
          '}\n';
      final CssLanguageService service = _service('less');
      final List<CssDocumentSymbol> symbols = service.documentSymbols(text);
      expect(symbols, hasLength(1));
      final CssDocumentSymbol x = symbols.single;
      expect(x.name, '.x');
      expect(x.children.map((CssDocumentSymbol s) => s.name), <String>[
        '@media screen',
        '.s',
        '@keyframes outer',
      ]);
      expect(x.children[0].children.single.name, '@keyframes fade');
      expect(x.children[2].children, isEmpty);
      expect(
        service
            .documentSymbols(text)
            .expand((CssDocumentSymbol s) => s.children)
            .where((CssDocumentSymbol s) => s.name == '@font-face'),
        isEmpty,
      );
    });
  });

  group('CSS symbol parity fixes', () {
    test('nested @font-face/@keyframes are not symbols in CSS rulesets', () {
      const String text = '.x {\n'
          '  @media screen { .m { color: red; } }\n'
          '  @supports (display: grid) { .s { display: grid; } }\n'
          '  @font-face { font-family: F; }\n'
          '  @keyframes fade { from { opacity: 0; } }\n'
          '  @layer x { .l { color: red; } }\n'
          '  @container (min-width: 10px) { .c { color: red; } }\n'
          '}\n';
      final CssLanguageService service = CssLanguageService();
      final List<CssDocumentSymbol> symbols = service.documentSymbols(text);
      expect(symbols, hasLength(1));
      expect(symbols.single.children.map((CssDocumentSymbol s) => s.name),
          <String>['@media screen', '.s', '.l', '.c']);
      final List<String> flat = service
          .symbolInformations(text)
          .map((CssSymbolInformation s) => s.name)
          .toList();
      expect(
        flat,
        <String>['.x', '@media screen', '.m', '.s', '.l', '.c'],
      );
    });

    test('empty CSS @media selection is the opening brace, not the at-rule', () {
      const String text = '@media /*only*/ {\n  a { color: red; }\n}\n';
      final CssDocumentSymbol media =
          CssLanguageService().documentSymbols(text).single;
      expect(media.name, '@media ');
      expect(media.selectionRange, hasRange(1, 17, 1, 17));
    });
  });

  group('folding behaviour', () {
    test('// region markers fold as region for SCSS/LESS only', () {
      const String text = '// #region A\n'
          '.a {\n'
          '  color: red;\n'
          '}\n'
          '// #endregion\n';
      for (final String language in <String>['scss', 'less']) {
        final List<CssFoldingRange> ranges = _service(language).foldingRanges(text);
        expect(
          ranges,
          <CssFoldingRange>[
            CssFoldingRange(
              startLine: 1,
              endLine: 5,
              kind: CssFoldingRangeKind.region,
            ),
            const CssFoldingRange(startLine: 2, endLine: 3),
          ],
          reason: language,
        );
      }
      // CSS has no `//` comments: only the brace block folds.
      expect(
        CssLanguageService().foldingRanges(text),
        <CssFoldingRange>[const CssFoldingRange(startLine: 2, endLine: 3)],
      );
    });

    test('nested line regions sort like upstream (outer, block, inner)', () {
      const String text = '// #region outer\n'
          '.a {\n'
          '  // #region inner\n'
          '  color: red;\n'
          '  // #endregion\n'
          '}\n'
          '// #endregion\n';
      for (final String language in <String>['scss', 'less']) {
        expect(
          _service(language).foldingRanges(text),
          <CssFoldingRange>[
            CssFoldingRange(
              startLine: 1,
              endLine: 7,
              kind: CssFoldingRangeKind.region,
            ),
            const CssFoldingRange(startLine: 2, endLine: 5),
            CssFoldingRange(
              startLine: 3,
              endLine: 5,
              kind: CssFoldingRangeKind.region,
            ),
          ],
          reason: language,
        );
      }
    });

    test('malformed line region marker does not start a region', () {
      const String text = '// #regionA\n'
          '.a {\n'
          '  color: red;\n'
          '}\n'
          '// #endregion\n';
      expect(
        _service('scss').foldingRanges(text),
        <CssFoldingRange>[const CssFoldingRange(startLine: 2, endLine: 3)],
      );
      expect(
        _service('less').foldingRanges(text),
        <CssFoldingRange>[const CssFoldingRange(startLine: 2, endLine: 3)],
      );
    });

    test('rangeLimit keeps the sorted non-overlapping prefix', () {
      const String text = '// #region A\n'
          '.a {\n'
          '  color: red;\n'
          '}\n'
          '// #endregion\n'
          '.b {\n'
          '  color: blue;\n'
          '}\n';
      final List<CssFoldingRange> unlimited =
          _service('scss').foldingRanges(text);
      expect(unlimited, hasLength(3));
      expect(
        _service('scss').foldingRanges(text, rangeLimit: 1),
        <CssFoldingRange>[
          CssFoldingRange(
            startLine: 1,
            endLine: 5,
            kind: CssFoldingRangeKind.region,
          ),
        ],
      );
      expect(
        _service('less').foldingRanges(text, rangeLimit: 2),
        <CssFoldingRange>[
          CssFoldingRange(
            startLine: 1,
            endLine: 5,
            kind: CssFoldingRangeKind.region,
          ),
          const CssFoldingRange(startLine: 2, endLine: 3),
        ],
      );
      expect(_service('scss').foldingRanges(text, rangeLimit: 0), unlimited);
    });

    test('multiline SCSS #{ and LESS @{ interpolation braces fold', () {
      const String scssText = '\$x: 1px;\n'
          '.item-#{\n'
          '  \$x\n'
          '} {\n'
          '  color: red;\n'
          '}\n';
      expect(
        _service('scss').foldingRanges(scssText),
        <CssFoldingRange>[
          const CssFoldingRange(startLine: 2, endLine: 3),
          const CssFoldingRange(startLine: 4, endLine: 5),
        ],
      );
      const String lessText = '@p: red;\n'
          '.x-@{\n'
          '  @p\n'
          '} {\n'
          '  color: red;\n'
          '}\n';
      expect(
        _service('less').foldingRanges(lessText),
        <CssFoldingRange>[
          const CssFoldingRange(startLine: 2, endLine: 3),
          const CssFoldingRange(startLine: 4, endLine: 5),
        ],
      );
    });
  });
}

/// Matcher for a 1-based inclusive/exclusive range (start/end line+column).
Matcher hasRange(int startLine, int startColumn, int endLine, int endColumn) {
  return isA<Range>()
      .having((Range r) => r.startLineNumber, 'startLine', startLine)
      .having((Range r) => r.startColumn, 'startColumn', startColumn)
      .having((Range r) => r.endLineNumber, 'endLine', endLine)
      .having((Range r) => r.endColumn, 'endColumn', endColumn);
}
