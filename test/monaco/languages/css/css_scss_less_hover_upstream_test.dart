// SCSS / LESS hover tests (wave142).
//
// Upstream `vscode-css-languageservice@6.2.14` (the package Monaco 0.57's CSS
// worker drives) exposes one shared `CSSHover` (`services/cssHover.js`) for
// CSS, SCSS and LESS. `doHover(document, position, stylesheet, settings)`
// walks `getNodePath` top-down and switches on the parser node:
//
//   * `Media`       -> remembers `{isMedia: true, text: /@media[^{]+/}` used
//                      as the prefix of nested selector hovers;
//   * `Selector`    -> `SelectorPrinting.selectorToMarkedString` (HTML
//                      element skeleton + specificity), range = selector,
//                      then stops;
//   * `SimpleSelector` -> same via `simpleSelectorToMarkedString` unless
//                      its text starts with `@` (sass `@at-root`); stops;
//   * `Declaration` -> `getFullPropertyName()` lookup in the CSS data
//                      provider, markdown docs, range = declaration;
//   * `UnknownAtRule` -> at-keyword lookup (`@counter-style`,
//                      `@font-feature-values`), range = at-keyword;
//   * `PseudoSelector` -> pseudo class/element data docs; dead code in
//                       6.2.14 (always pre-empted by `Selector` /
//                       `SimpleSelector`), see the wave151 proof test below.
//
// SCSS and LESS differ only through the parser AST built by `SCSSParser` /
// `LESSParser`: nesting selectors (`&`, `&__elem`, `&--modifier`), `%`
// placeholders, selector interpolation (`#{...}`, `@{...}`), `@at-root` rules
// (`SelectorPlaceholder` + optional query/trailing selectors), `@extend`
// targets (`SimpleSelector` children of `ExtendsReference`), LESS
// `:extend(...)` (a `LessExtend` node that prints no HTML attribute but still
// counts as a pseudo class), nested properties (`font: { family: ... }`
// concatenates the parent declaration name), keyframe selectors
// (`KeyframeSelector`, no hover branch), and `@supports (...)` condition
// declarations (`SupportsCondition > Declaration`).
//
// Wave142 ports the contained SCSS/LESS slice on top of
// `css_scss_less_parser.dart`:
//   * `css_hover.dart`: language-aware node walk (nested property full names,
//     `@at-root` selector hover, `@extend` target hover, `@supports`
//     condition declarations, keyframe selector null);
//   * `css_selector_printing.dart`: interpolation/suffix merging, `%`/`@`
//     placeholder specificity, SCSS/LESS attribute selectors decoded from
//     their span, LESS `:extend(...)`, parent chains through
//     media/support/control at-rules, and synthetic selector printing for
//     `@at-root` and `@extend` targets;
//   * `css_scss_less_parser.dart`: the at-rule prelude scan now skips
//     `#{...}` / `@{...}` interpolation braces, so `@media #{$q} { ... }`
//     inside a rule keeps its block/children.
//
// The oracle was captured node by node by
// `tools/capture_scss_less_hover.mjs` into
// `reference/upstream_scss_less_hover_reference.json` (835 cases, all covered
// parity: 16 CSS sanity + 724 SCSS + 95 LESS). Wave147 closed the last four
// parser-shape deviations (multiple selector interpolations `.#{$a}-#{$b}`,
// `$a[#{$k}="x"]` attribute selectors, `&-#{$x}` suffix interpolation).
// Wave153 added 19 `@at-root` selector / LESS guard probes, wave158 added 532
// probes: every offset of the two invalid multi-condition `@at-root` headers
// and nine malformed query shapes recovered by the same placeholder grammar
// (their hover is the recovered `Selector` range only; see the wave158 test).
// Dart never runs Node; every expectation here is committed test data.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

import 'css_test_support.dart';

const String _referencePath =
    'test/monaco/languages/css/reference/'
    'upstream_scss_less_hover_reference.json';

Map<String, dynamic> _loadReference() {
  final File file = File(_referencePath);
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

CssLanguageService _service(String language) =>
    CssLanguageService(languageId: language);

CssHover? _hover(CssLanguageService service, Map<String, dynamic> entry) {
  final List<int> position = (entry['position'] as List<dynamic>).cast<int>();
  return service.hover(
    entry['text'] as String,
    Position(position[0], position[1]),
  );
}

String _specificityOf(CssHover hover) => hover.markedStrings.last.value;

String _nameOf(
  String language,
  String text,
  String needle, {
  int occurrence = 1,
  int delta = 0,
  String? inContext,
}) {
  String search = text;
  int base = 0;
  if (inContext != null) {
    int index = -1;
    for (int i = 0; i < occurrence; i++) {
      index = text.indexOf(inContext, index + 1);
      if (index < 0) throw StateError('context not found: $inContext');
    }
    search = inContext;
    base = index;
    occurrence = 1;
  }
  int index = -1;
  for (int i = 0; i < occurrence; i++) {
    index = search.indexOf(needle, index + 1);
    if (index < 0) throw StateError('needle not found: $needle');
  }
  final int offset = base + index + delta;
  final String before = text.substring(0, offset);
  final int line = before.split('\n').length;
  final int column = offset - before.lastIndexOf('\n');
  return '$line:$column';
}

Position _at(
  String text,
  String needle, {
  int occurrence = 1,
  int delta = 0,
  String? inContext,
}) {
  final String spec = _nameOf(
    '',
    text,
    needle,
    occurrence: occurrence,
    delta: delta,
    inContext: inContext,
  );
  final List<String> parts = spec.split(':');
  return Position(int.parse(parts[0]), int.parse(parts[1]));
}

void main() {
  final Map<String, dynamic> reference = _loadReference();
  final List<Map<String, dynamic>> cases = (reference['cases'] as List<dynamic>)
      .cast<Map<String, dynamic>>();

  group('upstream SCSS/LESS hover parity', () {
    for (final Map<String, dynamic> entry in cases) {
      if (entry['covered'] != true) continue;
      final String name = entry['name'] as String;
      final String language = entry['language'] as String;
      final String text = entry['text'] as String;
      test('$language $name', () {
        final CssLanguageService service = _service(language);
        final CssHover? actual = _hover(service, entry);
        expectJsonEquals(
          hoverToJson(actual),
          entry['hover'],
          reason: 'hover/$language/$name',
        );
        // Same document, explicit parse result path: hover is a pure
        // function of the parsed AST.
        final List<int> position = (entry['position'] as List<dynamic>)
            .cast<int>();
        final CssHover? explicit = service.hover(
          text,
          Position(position[0], position[1]),
          parsed: service.parse(text),
        );
        expectJsonEquals(
          hoverToJson(explicit),
          entry['hover'],
          reason: 'hover/$language/$name/parsed',
        );
      });
    }
  });

  group(
    'documented SCSS/LESS hover deviations (port still differs from upstream)',
    () {
      for (final Map<String, dynamic> entry in cases) {
        if (entry['covered'] == true) continue;
        final String name = entry['name'] as String;
        final String language = entry['language'] as String;
        final String note = entry['note'] as String? ?? '';
        test('$language $name', () {
          expect(
            note,
            isNotEmpty,
            reason: 'uncovered hover cases must document the deviation',
          );
          final CssLanguageService service = _service(language);
          final CssHover? actual = _hover(service, entry);
          expect(
            jsonEncode(hoverToJson(actual)),
            isNot(jsonEncode(entry['hover'])),
            reason:
                'The port now matches upstream for this case: promote it to '
                'covered:true in tools/capture_scss_less_hover.mjs, regenerate '
                'the reference and move it to the parity group.\n'
                'Recorded deviation: $note',
          );
        });
      }
    },
  );

  group('SCSS/LESS hover semantics beyond the reference samples', () {
    test(
      'SCSS nested property shows the parent declaration docs and range',
      () {
        const String text =
            'a {\n  font: {\n    family: serif;\n    size: 12px;\n  }\n}\n';
        final CssLanguageService service = _service('scss');
        for (final Position position in <Position>[
          _at(text, 'family'),
          _at(text, 'size'),
          _at(text, 'font'),
        ]) {
          final CssHover? hover = service.hover(text, position);
          expect(hover, isNotNull);
          expect(hover!.kind, CssHoverContentsKind.markdown);
          expect(
            hover.markdown,
            contains("Shorthand property for setting 'font"),
          );
          expect(
            hover.markdown,
            isNot(contains('at-rule descriptor, used with the @page')),
            reason:
                'nested `size` must not resolve the @page `size` descriptor',
          );
          expect(hover.range!.startLineNumber, 2);
          expect(hover.range!.startColumn, 3);
          expect(hover.range!.endLineNumber, 5);
          expect(hover.range!.endColumn, 4);
        }
      },
    );

    test(
      'deeply nested SCSS properties keep the outermost declaration docs',
      () {
        const String text =
            'a {\n  border: {\n    top: {\n      color: red;\n    }\n  }\n}\n';
        final CssLanguageService service = _service('scss');
        final CssHover? hover = service.hover(
          text,
          _at(text, 'color', inContext: '      color: red;'),
        );
        expect(hover, isNotNull);
        expect(
          hover!.markdown,
          contains(
            'Shorthand property for setting border width, style, and color',
          ),
        );
        expect(hover.range!.startLineNumber, 2);
        expect(hover.range!.endLineNumber, 6);
      },
    );

    test('SCSS selector interpolation prints the full class text', () {
      const String text = '.item-#{\$i} { color: red; }\n';
      final CssLanguageService service = _service('scss');
      final CssHover? hover = service.hover(text, _at(text, '.item-'));
      expect(hover, isNotNull);
      expect(hover!.kind, CssHoverContentsKind.markedStrings);
      expect(hover.markedStrings.first.language, 'html');
      expect(hover.markedStrings.first.value, '<element class="item-#{\$i}">');
      expect(_specificityOf(hover), contains('(0, 1, 0)'));
      expect(hover.range!.startLineNumber, 1);
      expect(hover.range!.startColumn, 1);
      expect(hover.range!.endColumn, 12);
    });

    test('SCSS selector interpolation suffix and tag interpolation', () {
      const String text =
          r'$name: foo;'
          '\n'
          r'.#{$name}-suffix {'
          '\n'
          r'  color: blue;'
          '\n'
          r'}'
          '\n'
          r'#{$name} {'
          '\n'
          r'  color: green;'
          '\n'
          r'}';
      final CssLanguageService service = _service('scss');
      final CssHover? suffix = service.hover(
        text,
        _at(
          text,
          '#{\$name}-suffix',
          inContext: '.#{\$name}-suffix {',
          delta: 1,
        ),
      );
      expect(
        suffix!.markedStrings.first.value,
        '<element class="#{\$name}-suffix">',
      );
      expect(_specificityOf(suffix), contains('(0, 1, 0)'));
      final CssHover? tag = service.hover(
        text,
        _at(text, '#{\$name}', occurrence: 2),
      );
      expect(tag!.markedStrings.first.value, '<#{\$name}>');
      expect(_specificityOf(tag), contains('(0, 0, 1)'));
    });

    test('ampersand suffix merges into the parent class/id (SCSS and LESS)', () {
      const String scssText =
          '.block {\n  &__elem { color: white; }\n  &--modifier { color: pink; }\n}\n';
      final CssLanguageService scss = _service('scss');
      CssHover? hover = scss.hover(scssText, _at(scssText, '&__elem'));
      expect(hover!.markedStrings.first.value, '<element class="block__elem">');
      expect(_specificityOf(hover), contains('(0, 0, 0)'));
      hover = scss.hover(scssText, _at(scssText, '&--modifier'));
      expect(
        hover!.markedStrings.first.value,
        '<element class="block--modifier">',
      );
      expect(_specificityOf(hover), contains('(0, 0, 0)'));

      const String lessText = '.a {\n  &-suffix { color: white; }\n}\n';
      final CssHover? lessHover = _service('less')
          .hover(lessText, _at(lessText, '&-suffix'));
      expect(
        lessHover!.markedStrings.first.value,
        '<element class="a-suffix">',
      );
      expect(_specificityOf(lessHover), contains('(0, 0, 0)'));
    });

    test('placeholder rules count zero specificity; @extend targets hover', () {
      const String text = '%ph {\n  color: red;\n}\n.a {\n  @extend %ph;\n}\n';
      final CssLanguageService service = _service('scss');
      final CssHover? placeholder = service.hover(text, _at(text, '%ph {'));
      expect(placeholder!.markedStrings.first.value, '<%ph>');
      expect(_specificityOf(placeholder), contains('(0, 0, 0)'));

      final CssHover? extendTarget = service.hover(
        text,
        _at(text, '%ph', inContext: '@extend %ph'),
      );
      expect(extendTarget!.kind, CssHoverContentsKind.markedStrings);
      expect(extendTarget.markedStrings.first.value, '<%ph>');
      expect(_specificityOf(extendTarget), contains('(0, 0, 0)'));
      expect(extendTarget.range!.startLineNumber, 5);
      expect(extendTarget.range!.startColumn, 11);
      expect(extendTarget.range!.endColumn, 14);

      expect(service.hover(text, _at(text, '@extend')), isNull);
    });

    test('SCSS @extend compound/tag/optional targets', () {
      const String text =
          '.a { @extend .b.c:hover; }\n.a { @extend .b !optional; }\n.a { @extend div; }\n';
      final CssLanguageService service = _service('scss');
      final CssHover? compound = service.hover(
        text,
        _at(text, '.b', inContext: '@extend .b.c:hover'),
      );
      expect(
        compound!.markedStrings.first.value,
        '<element class="b c" :hover>',
      );
      expect(_specificityOf(compound), contains('(0, 3, 0)'));
      expect(compound.range!.startLineNumber, 1);
      expect(compound.range!.startColumn, 14);
      expect(compound.range!.endColumn, 24);

      final CssHover? tag = service.hover(
        text,
        _at(text, 'div', inContext: '@extend div'),
      );
      expect(tag!.markedStrings.first.value, '<div>');
      expect(_specificityOf(tag), contains('(0, 0, 1)'));

      // The `!optional` keyword is outside the extend target.
      expect(
        service.hover(text, _at(text, 'optional', inContext: '!optional')),
        isNull,
      );
    });

    test('SCSS @at-root selector hovers include the parent rule chain', () {
      const String text = '.foo {\n  @at-root .bar { color: red; }\n}\n';
      final CssLanguageService service = _service('scss');
      final CssHover? hover = service.hover(
        text,
        _at(text, '.bar', inContext: '@at-root .bar'),
      );
      expect(hover!.kind, CssHoverContentsKind.markedStrings);
      expect(
        hover.markedStrings.first.value,
        '<element class="foo">\n  …\n    <element>\n      …\n        <element class="bar">',
      );
      expect(_specificityOf(hover), contains('(0, 1, 0)'));
      expect(hover.range!.startLineNumber, 2);
      expect(hover.range!.startColumn, 3);
      expect(hover.range!.endColumn, 16);
      // The declaration inside the @at-root block still gets property hover.
      final CssHover? decl = service.hover(
        text,
        _at(text, 'color', inContext: '@at-root .bar { color: red; }'),
      );
      expect(decl!.kind, CssHoverContentsKind.markdown);
      expect(decl.markdown, contains("Sets the color of an element's text"));
    });

    test('SCSS @at-root query and bare-block selectors', () {
      const String queryText =
          '.foo {\n  @at-root (without: media) {\n    .bar { color: red; }\n  }\n}\n';
      final CssLanguageService service = _service('scss');
      final CssHover? atRoot = service.hover(
        queryText,
        _at(queryText, '@at-root'),
      );
      expect(
        atRoot!.markedStrings.first.value,
        '<element class="foo">\n  …\n    <@at-root>',
      );
      expect(_specificityOf(atRoot), contains('(0, 0, 0)'));
      expect(atRoot.range!.startLineNumber, 2);
      expect(atRoot.range!.endColumn, 28);

      final CssHover? bar = service.hover(
        queryText,
        _at(queryText, '.bar', inContext: '    .bar {'),
      );
      expect(
        bar!.markedStrings.first.value,
        '<element class="foo">\n  …\n    <@at-root>\n      …\n        <element class="bar">',
      );

      const String blockText =
          '.foo {\n  @at-root {\n    .bar { color: red; }\n  }\n}\n';
      final CssHover? bare = service.hover(
        blockText,
        _at(blockText, '@at-root'),
      );
      expect(bare, isNotNull);
      expect(bare!.kind, CssHoverContentsKind.markedStrings);
      expect(bare.markedStrings, isEmpty);
      expect(bare.range!.startLineNumber, 2);
      expect(bare.range!.startColumn, 3);
      expect(bare.range!.endColumn, 11);
      // The bare @at-root selector stops the parent-rule walk: `.bar` prints
      // standalone (no `.foo` element).
      final CssHover? inner = service.hover(blockText, _at(blockText, '.bar'));
      expect(inner!.markedStrings.first.value, '<element class="bar">');
    });

    test(
      'SCSS nested @at-root inside a nested rule keeps outer parent chains',
      () {
        const String text =
            '.foo {\n  .bar {\n    @at-root .baz { color: red; }\n  }\n}\n';
        final CssHover? hover = _service('scss')
            .hover(text, _at(text, '.baz', inContext: '@at-root .baz'));
        expect(
          hover!.markedStrings.first.value,
          '<element class="foo">\n  …\n    <element class="bar">\n      …\n        <element>\n          …\n            <element class="baz">',
        );
      },
    );

    test('keyframe selectors have no hover in SCSS/LESS (from, 50%, to)', () {
      const String text =
          '@keyframes fade {\n  from { opacity: 0; }\n  50% { opacity: .5; }\n  to { opacity: 1; }\n}\n';
      final CssLanguageService scss = _service('scss');
      expect(scss.hover(text, _at(text, 'from')), isNull);
      expect(scss.hover(text, _at(text, '50%')), isNull);
      expect(scss.hover(text, _at(text, 'to')), isNull);
      // Declarations inside the keyframe rule still hover.
      final CssHover? decl = scss.hover(
        text,
        _at(text, 'opacity', inContext: '  from { opacity: 0; }'),
      );
      expect(decl!.markdown, contains('Opacity of an element'));
      final CssLanguageService less = _service('less');
      expect(less.hover(text, _at(text, 'from')), isNull);
    });

    test('@supports condition declarations hover (SCSS/LESS/CSS)', () {
      const String simple = '@supports (display: grid) {}\n';
      for (final String language in <String>['css', 'scss', 'less']) {
        final CssHover? hover = _service(language)
            .hover(simple, _at(simple, 'display'));
        expect(hover, isNotNull, reason: language);
        expect(
          hover!.markdown,
          contains("In combination with 'float' and 'position'"),
        );
        expect(hover.range!.startLineNumber, 1);
        expect(hover.range!.startColumn, 12);
        expect(hover.range!.endColumn, 25);
      }
      // Upstream `not (...)` attaches only its single parenthesized operand:
      // a following `and (...)` is left unparsed (no hover there).
      const String negated =
          '@supports not (display: grid) and (color: red) {}\n';
      final CssLanguageService scss = _service('scss');
      final CssHover? display = scss.hover(negated, _at(negated, 'display'));
      expect(display!.range!.startColumn, 16);
      expect(display.range!.endColumn, 29);
      expect(
        scss.hover(negated, _at(negated, 'color', inContext: '(color: red)')),
        isNull,
      );
      // A same-operator conjunction attaches every operand.
      const String conjunction =
          '@supports (display: grid) and (color: red) {}\n';
      expect(
        scss
            .hover(
              conjunction,
              _at(conjunction, 'color', inContext: '(color: red)'),
            )!
            .markdown,
        contains("Sets the color of an element's text"),
      );
    });

    test('selectors nested in @media/@supports/at-rule bodies expand their outer rule', () {
      for (final String language in <String>['css', 'scss', 'less']) {
        final CssLanguageService service = _service(language);
        const String media =
            '.a {\n  @media screen {\n    .b { color: red; }\n  }\n}\n';
        final CssHover? inMedia = service.hover(media, _at(media, '.b'));
        expect(
          inMedia!.markedStrings.first.value,
          '@media screen \n … <element class="a">\n  …\n    <element class="b">',
          reason: '$language media parent chain',
        );
        const String supports =
            '.a {\n  @supports (display: grid) {\n    .b { color: red; }\n  }\n}\n';
        final CssHover? inSupports = service.hover(
          supports,
          _at(supports, '.b'),
        );
        expect(
          inSupports!.markedStrings.first.value,
          '<element class="a">\n  …\n    <element class="b">',
          reason: '$language supports parent chain',
        );
      }
    });

    test('SCSS/LESS attribute selectors decode their span text', () {
      final CssLanguageService scss = _service('scss');
      const String basic = 'a[href="x"] { color: red; }\n';
      expect(
        scss.hover(basic, _at(basic, 'href'))!.markedStrings.first.value,
        '<a href="x">',
      );
      const String contains = 'a[href*="x"] { color: red; }\n';
      expect(
        scss.hover(contains, _at(contains, 'href'))!.markedStrings.first.value,
        '<a href="…x…">',
      );
      const String noValue = 'a[disabled] { color: red; }\n';
      expect(
        scss
            .hover(noValue, _at(noValue, 'disabled'))!
            .markedStrings
            .first
            .value,
        '<a disabled>',
      );
      const String multi = 'a[href="x"][target="_blank"] { color: red; }\n';
      expect(
        scss.hover(multi, _at(multi, 'href'))!.markedStrings.first.value,
        '<a href="x" target="_blank">',
      );
      final CssLanguageService less = _service('less');
      expect(
        less.hover(basic, _at(basic, 'href'))!.markedStrings.first.value,
        '<a href="x">',
      );
    });

    test(
      'LESS :extend(...) prints no attribute but keeps pseudo specificity',
      () {
        const String text =
            '.base { color: red; }\n.a:extend(.base) { color: blue; }\n';
        final CssHover? hover = _service('less')
            .hover(text, _at(text, '.a:extend'));
        expect(hover!.markedStrings.first.value, '<element class="a">');
        expect(_specificityOf(hover), contains('(0, 2, 0)'));
        expect(hover.range!.startLineNumber, 2);
        expect(hover.range!.endColumn, 17);
      },
    );

    test('SCSS @media interpolation in a nested rule keeps the media prefix and block', () {
      const String text =
          r'$q: screen;'
          '\n'
          r'.a {'
          '\n'
          r'  @media #{$q} {'
          '\n'
          r'    .b { color: red; }'
          '\n'
          r'  }'
          '\n'
          r'}';
      final CssLanguageService service = _service('scss');
      final CssHover? hover = service.hover(
        text,
        _at(text, '.b', inContext: '    .b {'),
      );
      expect(hover, isNotNull);
      expect(
        hover!.markedStrings.first.value,
        '@media #\n … <element class="a">\n  …\n    <element class="b">',
      );
      final CssHover? decl = service.hover(
        text,
        _at(text, 'color', inContext: '    .b { color: red; }'),
      );
      expect(decl!.markdown, contains("Sets the color of an element's text"));
    });

    test(
      'LESS selector interpolation with trailing suffix prints as one class',
      () {
        const String text = '@x: a;\n.foo-@{x}-bar { color: red; }\n';
        final CssHover? hover = _service('less')
            .hover(text, _at(text, '.foo-'));
        expect(
          hover!.markedStrings.first.value,
          '<element class="foo-@{x}-bar">',
        );
        expect(_specificityOf(hover), contains('(0, 1, 0)'));
      },
    );

    test(
      'SCSS selector interpolation trailing suffix merges into one class',
      () {
        const String text =
            r'$x: a;'
            '\n'
            r'.foo-#{$x}-bar { color: red; }'
            '\n';
        final CssHover? hover = _service('scss')
            .hover(text, _at(text, '.foo-'));
        expect(
          hover!.markedStrings.first.value,
          r'<element class="foo-#{$x}-bar">',
        );
        expect(_specificityOf(hover), contains('(0, 1, 0)'));
        expect(hover.range!.startColumn, 1);
        expect(hover.range!.endColumn, 15);
      },
    );

    test('hover outside any node returns null; comments are not hovered', () {
      const String text =
          '// color: red;\n/* color: blue */\na {\n  // color: green;\n  color: red;\n}\n';
      for (final String language in <String>['scss', 'less']) {
        final CssLanguageService service = _service(language);
        expect(
          service.hover(text, _at(text, 'color', inContext: '// color: red;')),
          isNull,
        );
        expect(
          service.hover(
            text,
            _at(text, 'color', inContext: '/* color: blue */'),
          ),
          isNull,
        );
        expect(
          service.hover(
            text,
            _at(text, 'color', inContext: '  // color: green;'),
          ),
          isNull,
        );
        expect(
          service.hover(text, _at(text, 'color', inContext: '  color: red;')),
          isNotNull,
        );
      }
    });

    test('PseudoSelector data branch is unreachable upstream (selector wins)',
        () {
      // Upstream 6.2.14 creates `PseudoSelector` nodes only through
      // `_parsePseudo()` <- `_parseSimpleSelectorBody()` <-
      // `_parseSimpleSelector()`. SCSS `@extend` puts that SimpleSelector
      // directly under ExtendsReference; all other paths wrap it in a
      // Selector. `getNodePath` is top-down and CSSHover handles `Selector` /
      // `SimpleSelector` with a `break` before the `PseudoSelector` data
      // branch ever runs. Wave151 verified this by sweeping every position of
      // the pseudo probes: a PseudoSelector is always preceded by one of
      // those branches, so the hover is selector printing (marked strings +
      // selector range), never pseudo-class/pseudo-element markdown docs with
      // the pseudo node range.
      for (final ({String language, String text, Position position,
          String html, String specificity, List<int> range}) probe
          in <({String language, String text, Position position, String html,
              String specificity, List<int> range})>[
        (
          language: 'css',
          text: 'a:hover { color: red; }',
          position: Position(1, 2),
          html: '<a :hover>',
          specificity: '(0, 1, 1)',
          range: <int>[1, 1, 1, 8],
        ),
        (
          language: 'css',
          text: 'a::before { content: "x"; }',
          position: Position(1, 2),
          html: '<a ::before>',
          specificity: '(0, 0, 2)',
          range: <int>[1, 1, 1, 10],
        ),
        (
          language: 'scss',
          text: '.block {\n  &:hover { color: red; }\n}\n',
          position: Position(2, 3),
          html: '<element class="block" :hover>',
          specificity: '(0, 1, 0)',
          range: <int>[2, 3, 2, 10],
        ),
        (
          language: 'scss',
          text: '.a { @extend .b.c:hover; }\n',
          position: Position(1, 18),
          html: '<element class="b c" :hover>',
          specificity: '(0, 3, 0)',
          range: <int>[1, 14, 1, 24],
        ),
        (
          language: 'less',
          text: '.a {\n  &:hover { color: blue; }\n}\n',
          position: Position(2, 3),
          html: '<element class="a" :hover>',
          specificity: '(0, 1, 0)',
          range: <int>[2, 3, 2, 10],
        ),
      ]) {
        final CssHover? hover =
            _service(probe.language).hover(probe.text, probe.position);
        expect(hover, isNotNull, reason: probe.language);
        // Selector printing returns MarkedString[] (html + specificity); the
        // unreachable PseudoSelector branch would instead return one markdown
        // data entry for the pseudo class/element.
        expect(
          hover!.kind,
          CssHoverContentsKind.markedStrings,
          reason: probe.language,
        );
        expect(hover.markedStrings.first.value, probe.html,
            reason: probe.language);
        expect(_specificityOf(hover), contains(probe.specificity),
            reason: probe.language);
        expect(
          <int>[
            hover.range!.startLineNumber,
            hover.range!.startColumn,
            hover.range!.endLineNumber,
            hover.range!.endColumn,
          ],
          probe.range,
          reason: probe.language,
        );
      }
    });
  });

  group('reference bookkeeping', () {
    test('every case is classified as covered or a documented deviation', () {
      expect(cases, isNotEmpty);
      expect(reference['meta'], isA<Map<String, dynamic>>());
      final Map<String, dynamic> meta =
          reference['meta'] as Map<String, dynamic>;
      expect(meta['cssLanguageServiceVersion'], '6.2.14');
      expect(meta['captureScript'], 'tools/capture_scss_less_hover.mjs');
      for (final Map<String, dynamic> entry in cases) {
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
        final List<int> position = (entry['position'] as List<dynamic>)
            .cast<int>();
        expect(position, hasLength(2), reason: '${entry['name']}');
        expect(
          position[0],
          greaterThanOrEqualTo(1),
          reason: '${entry['name']}',
        );
        expect(
          position[1],
          greaterThanOrEqualTo(1),
          reason: '${entry['name']}',
        );
        final List<String> lines = (entry['text'] as String).split('\n');
        expect(
          position[0],
          lessThanOrEqualTo(lines.length),
          reason: '${entry['name']}',
        );
        expect(
          position[1],
          lessThanOrEqualTo(lines[position[0] - 1].length + 1),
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
        final Object? hover = entry['hover'];
        if (hover != null) {
          final Map<String, dynamic> map = hover as Map<String, dynamic>;
          expect(
            map.containsKey('contents'),
            isTrue,
            reason: '${entry['name']}',
          );
          final List<dynamic> range = map['range'] as List<dynamic>;
          expect(range, hasLength(4), reason: '${entry['name']}');
          expect(
            range[0],
            lessThanOrEqualTo(range[2]),
            reason: '${entry['name']}',
          );
        }
      }
      final List<Map<String, dynamic>> covered = cases
          .where((Map<String, dynamic> c) => c['covered'] == true)
          .toList();
      final List<Map<String, dynamic>> residual = cases
          .where((Map<String, dynamic> c) => c['covered'] == false)
          .toList();
      expect(covered.length, 835);
      expect(residual, isEmpty);
      for (final String language in <String>['css', 'scss', 'less']) {
        expect(
          cases.where((Map<String, dynamic> c) => c['language'] == language),
          isNotEmpty,
          reason: 'hover cases missing $language',
        );
      }
      // The covered slice spans declarations, selectors, at-rules and
      // variables for both SCSS and LESS.
      for (final String language in <String>['scss', 'less']) {
        final List<Map<String, dynamic>> languageCases = covered
            .where((Map<String, dynamic> c) => c['language'] == language)
            .toList();
        expect(
          languageCases.where(
            (Map<String, dynamic> c) =>
                (c['name'] as String).contains('__decl') ||
                (c['name'] as String).contains('__declaration') ||
                (c['name'] as String).contains('__property') ||
                (c['name'] as String).contains('__forced') ||
                (c['name'] as String).contains('__outer'),
          ),
          isNotEmpty,
          reason: '$language declaration hover coverage',
        );
        expect(
          languageCases.where(
            (Map<String, dynamic> c) =>
                (c['name'] as String).contains('selector') ||
                (c['name'] as String).contains('__amp') ||
                (c['name'] as String).contains('__hover') ||
                (c['name'] as String).contains('__nested'),
          ),
          isNotEmpty,
          reason: '$language selector hover coverage',
        );
      }
    });
  });
}
