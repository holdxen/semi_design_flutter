// SCSS / LESS navigation tests (wave143).
//
// Upstream `vscode-css-languageservice@6.2.14` (the package Monaco 0.57's CSS
// worker drives) exposes the same navigation surface for CSS, SCSS and LESS:
//
//   findDefinition / findReferences / findDocumentHighlights / prepareRename /
//   doRename
//
// The language-specific part is the parser AST + shared
// `parser/cssSymbolScope.js`:
//
//   * `VariableDeclaration` (`$x: value` / `@x: value`), `Variable` (`$x` /
//     `@x`) and `FunctionParameter` symbols live in the enclosing
//     `Declarations` scope (`@for` / `@each` loop bindings too);
//   * `@mixin mx` / `.mx` / `#mx` and `@function fn` register their identifier
//     text as Mixin / Function symbols whose definition range is the whole
//     declaration;
//   * `MixinReference` / function-call identifiers carry `referenceTypes`
//     ([Mixin] / [Function]; LESS argument-less mixin references [Mixin,
//     Rule]); named mixin/function arguments are `FunctionArgument` nodes
//     whose `Variable` child redirects into the called function's body scope;
//   * `Symbols.findSymbolFromNode` promotes an `Interpolation` node to its
//     parent before resolving; `FunctionParameter` children resolve in their
//     body's `Declarations` scope;
//   * highlights come from `matchesSymbol` (same text + reference type +
//     same resolved symbol) or, without a symbol, same node type + same text
//     (`getHighlightKind`: Selector / custom-property Identifier / identifiers
//     under FunctionDeclaration, MixinDeclaration, Keyframe,
//     VariableDeclaration, FunctionParameter = Write, everything else Read).
//
// Wave143 ports the contained navigation slice over the completion parser AST
// (`css_scss_less_parser.dart` -> `css_navigation_ast.dart` ->
// `css_navigation.dart`), including:
//
//   * SCSS: variables (incl. `!default` / `!global` and declaration scopes),
//     mixins + `@include` + parameters + named arguments, `@function` calls +
//     named arguments + `@return`, `@for` / `@each` loop bindings,
//     placeholders / `@extend` targets (`!optional` excluded from the target
//     list), selector interpolation, `@mixin ... using (...)` content
//     parameters, custom properties / keyframes / animation names, nested
//     properties, `@media` / `@supports` preludes, `@at-root`,
//     `@import` / `@use` / `@forward` shapes, module namespaces (`as t`,
//     `with (...)`, `t.$primary`, `m.div(...)`), and the SCSS control
//     statements (`@if` / `@else if` / `@else`, `@while`, `@debug` / `@warn`
//     / `@error`, function-body `@return`, top-level `@return` -> unknown
//     at-rule);
//   * LESS: variables, mixins (parameters, defaults, named arguments,
//     `#id` mixins, argument-less `.mx` references), function calls, imports,
//     selector node shapes (SelectorInterpolation name leaves), guards
//     (`when (...)`), namespace references (`#ns > .m(...)`), lookups
//     (`@map[key]`), and selector-level `:extend(.foo)`;
//   * CSS sanity: 3 fixtures covering selectors / custom properties /
//     keyframes / imports (the full 48-fixture CSS navigation oracle remains
//     in `upstream_css_reference.json`).
//
// The oracle was captured node by node by
// `tools/capture_scss_less_navigation.mjs` into
// `reference/upstream_scss_less_navigation_reference.json`: 34 fixtures /
// 2,961 positions (CSS 3, SCSS 19, LESS 12), one case per character offset
// with `definition`, `highlights` (range + kind), `references`,
// `prepareRename` and `rename` (literal `RENAME_TO`). All 34 fixtures are
// covered at exact upstream parity; wave147 closed the last parser-shape gap
// (LESS block-level `&:extend(.foo);` inside a declarations block).
// Dart never runs Node; every expectation here is committed test data.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'css_test_support.dart';

const String _referencePath =
    'test/monaco/languages/css/reference/'
    'upstream_scss_less_navigation_reference.json';

Map<String, dynamic> _loadReference() {
  final File file = File(_referencePath);
  return jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
}

CssLanguageService _service(String language) =>
    CssLanguageService(languageId: language);

/// Runs the public `CssLanguageService` navigation surface for one captured
/// case and serialises it in the reference shape.
Map<String, dynamic> _navigationViaService(
  CssLanguageService service,
  String text,
  Map<String, dynamic> entry, {
  CssParseResult? parsed,
}) {
  final List<int> p = (entry['position'] as List<dynamic>).cast<int>();
  final Position position = Position(p[0], p[1]);
  final CssLocation? definition = service.definition(
    text,
    position,
    parsed: parsed,
  );
  final List<CssDocumentHighlight> highlights = service.documentHighlights(
    text,
    position,
    parsed: parsed,
  );
  final List<CssLocation> references = service.references(
    text,
    position,
    parsed: parsed,
  );
  final Range? prepare = service.prepareRename(
    text,
    position,
    parsed: parsed,
  );
  final List<CssTextEdit> edits = service.rename(
    text,
    position,
    navigationRenameTo,
    parsed: parsed,
  );
  return <String, dynamic>{
    'position': <int>[p[0], p[1]],
    'definition': definition == null ? null : rangeList(definition.range),
    'highlights': <Map<String, dynamic>>[
      for (final CssDocumentHighlight highlight in highlights)
        <String, dynamic>{
          'range': rangeList(highlight.range),
          'kind': highlight.kind.lspValue,
        },
    ],
    'references': <List<int>>[
      for (final CssLocation location in references)
        rangeList(location.range),
    ],
    'prepareRename': prepare == null ? null : rangeList(prepare),
    'rename': <Map<String, dynamic>>[
      for (final CssTextEdit edit in edits)
        <String, dynamic>{
          'range': rangeList(edit.range),
          'newText': edit.newText,
        },
    ],
  };
}

// ---------------------------------------------------------------------------
// Position / range helpers for the direct (non-oracle) semantic tests.
// ---------------------------------------------------------------------------

int _offsetOf(
  String text,
  String needle, {
  String? inContext,
  int occurrence = 1,
  int delta = 0,
}) {
  String search = text;
  int base = 0;
  if (inContext != null) {
    int contextIndex = -1;
    for (int i = 0; i < occurrence; i++) {
      contextIndex = text.indexOf(inContext, contextIndex + 1);
      if (contextIndex < 0) {
        throw StateError('context not found: $inContext');
      }
    }
    search = inContext;
    base = contextIndex;
    occurrence = 1;
  }
  int index = -1;
  for (int i = 0; i < occurrence; i++) {
    index = search.indexOf(needle, index + 1);
    if (index < 0) throw StateError('needle not found: $needle');
  }
  return base + index + delta;
}

Position _positionAt(String text, int offset) {
  final String before = text.substring(0, offset);
  final int line = '\n'.allMatches(before).length + 1;
  final int lastNewline = before.lastIndexOf('\n');
  return Position(line, offset - lastNewline);
}

Position _at(
  String text,
  String needle, {
  String? inContext,
  int occurrence = 1,
  int delta = 0,
}) => _positionAt(
  text,
  _offsetOf(
    text,
    needle,
    inContext: inContext,
    occurrence: occurrence,
    delta: delta,
  ),
);

Range _rangeAt(String text, int start, int end) {
  final Position startPosition = _positionAt(text, start);
  final Position endPosition = _positionAt(text, end);
  return Range(
    startPosition.lineNumber,
    startPosition.column,
    endPosition.lineNumber,
    endPosition.column,
  );
}

Range _range(
  String text,
  String needle, {
  String? inContext,
  int occurrence = 1,
  int delta = 0,
  int? length,
}) {
  final int start = _offsetOf(
    text,
    needle,
    inContext: inContext,
    occurrence: occurrence,
    delta: delta,
  );
  return _rangeAt(text, start, start + (length ?? needle.length));
}

List<Map<String, dynamic>> _highlightJson(
  List<CssDocumentHighlight> highlights,
) => <Map<String, dynamic>>[
  for (final CssDocumentHighlight highlight in highlights)
    <String, dynamic>{
      'range': rangeList(highlight.range),
      'kind': highlight.kind.lspValue,
    },
];

void main() {
  final Map<String, dynamic> reference = _loadReference();
  final List<Map<String, dynamic>> fixtures = (reference['fixtures']
          as List<dynamic>)
      .cast<Map<String, dynamic>>();

  // -------------------------------------------------------------------------
  // Upstream oracle parity: every character offset of every covered fixture.
  // -------------------------------------------------------------------------

  group('SCSS / LESS navigation matches the upstream reference', () {
    for (final Map<String, dynamic> fixture in fixtures) {
      if (fixture['covered'] != true) continue;
      final String name = fixture['name'] as String;
      final String language = fixture['language'] as String;
      final String text = fixture['text'] as String;
      final List<dynamic> cases = fixture['cases'] as List<dynamic>;
      test('$language $name', () {
        final CssLanguageService service = _service(language);
        expect(
          cases,
          hasLength((fixture['positions'] as List<dynamic>).length),
          reason: '$name captured cases must cover every captured position',
        );
        for (final dynamic rawCase in cases) {
          final Map<String, dynamic> expected =
              rawCase as Map<String, dynamic>;
          final List<int> position = (expected['position'] as List<dynamic>)
              .cast<int>();
          final Map<String, dynamic> actual = _navigationViaService(
            service,
            text,
            expected,
          );
          expectJsonEquals(
            actual,
            expected,
            reason: '$language/$name@$position',
          );
          // The explicit-parse path (same AST, caller-provided parse result)
          // must give the same navigation result.
          final CssParseResult parsed = service.parse(text);
          final Map<String, dynamic> explicit = _navigationViaService(
            service,
            text,
            expected,
            parsed: parsed,
          );
          expectJsonEquals(
            explicit,
            expected,
            reason: '$language/$name@$position/parsed',
          );
        }
      });
    }
  });

  group(
    'documented SCSS/LESS navigation deviations (port still differs)',
    () {
      for (final Map<String, dynamic> fixture in fixtures) {
        if (fixture['covered'] == true) continue;
        final String name = fixture['name'] as String;
        final String language = fixture['language'] as String;
        final String text = fixture['text'] as String;
        final String note = fixture['note'] as String? ?? '';
        test('$language $name', () {
          expect(
            note,
            isNotEmpty,
            reason: 'uncovered fixtures must document the deviation',
          );
          final CssLanguageService service = _service(language);
          int differing = 0;
          for (final dynamic rawCase in (fixture['cases'] as List<dynamic>)) {
            final Map<String, dynamic> expected =
                rawCase as Map<String, dynamic>;
            final Map<String, dynamic> actual = _navigationViaService(
              service,
              text,
              expected,
            );
            if (jsonEncode(actual) != jsonEncode(expected)) differing++;
          }
          expect(
            differing,
            greaterThan(0),
            reason:
                'The port now matches upstream for this fixture: promote it '
                'to covered in tools/capture_scss_less_navigation.mjs, '
                'regenerate the reference and move it to the parity group.\n'
                'Recorded deviation: $note',
          );
        });
      }
    },
  );

  // -------------------------------------------------------------------------
  // Direct upstream-derived semantics beyond the captured samples.
  // -------------------------------------------------------------------------

  group('SCSS navigation semantics', () {
    final CssLanguageService service = _service('scss');

    test('variables resolve the whole declaration and respect declaration '
        'scopes', () {
      const String text =
          r'''$c: red;
.a {
  $c: blue;
  color: $c;
}
.b { color: $c; }
''';
      final Position innerRef = _at(
        text,
        r'$c',
        inContext: r'color: $c;',
        occurrence: 1,
      );
      final Position outerRef = _at(
        text,
        r'$c',
        inContext: r'color: $c;',
        occurrence: 2,
      );
      // Symbol.node is the VariableDeclaration, not just the name variable.
      expect(
        service.definition(text, innerRef)!.range,
        _range(text, r'$c: blue'),
      );
      expect(
        service.definition(text, outerRef)!.range,
        _range(text, r'$c: red'),
      );
      // The declaration's name variable resolves the same symbol.
      expect(
        service.definition(
          text,
          _at(text, r'$c', inContext: r'$c: blue'),
        )!.range,
        _range(text, r'$c: blue'),
      );
      expect(
        service.definition(
          text,
          _at(text, r'$c', inContext: r'$c: red'),
        )!.range,
        _range(text, r'$c: red'),
      );
      // The inner declaration shadows the top-level one inside `.a` only.
      expect(
        _highlightJson(service.documentHighlights(text, innerRef)),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'$c', inContext: r'$c: blue'),
            ),
            'kind': 3,
          },
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'$c', inContext: r'color: $c;', occurrence: 1),
            ),
            'kind': 2,
          },
        ],
      );
      expect(
        _highlightJson(service.documentHighlights(text, outerRef)),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'$c', inContext: r'$c: red'),
            ),
            'kind': 3,
          },
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'$c', inContext: r'color: $c;', occurrence: 2),
            ),
            'kind': 2,
          },
        ],
      );
      // References are the highlights as locations, declaring occurrence
      // included and document-local.
      final List<CssLocation> references = service.references(text, innerRef);
      expect(references, hasLength(2));
      expect(references.every((CssLocation l) => l.uri == null), isTrue);
      expect(references.first.range, _range(text, r'$c', inContext: r'$c: blue'));
    });

    test('mixin definitions span the declaration; include parameters resolve '
        'in the mixin body scope', () {
      const String text =
          r'''@mixin mx($a, $b: 2px) {
  color: $a;
}
.a { @include mx(1px, $b: 3px); }
''';
      final Range mixinRange = _range(
        text,
        '@mixin mx(\$a, \$b: 2px) {\n  color: \$a;\n}',
      );
      final Position includeName = _at(text, 'mx', inContext: '@include mx');
      expect(service.definition(text, includeName)!.range, mixinRange);
      expect(
        _highlightJson(service.documentHighlights(text, includeName)),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(
              _range(text, 'mx', inContext: '@mixin mx'),
            ),
            'kind': 3,
          },
          <String, dynamic>{
            'range': rangeList(_range(text, 'mx', inContext: '@include mx')),
            'kind': 2,
          },
        ],
      );
      // `$a` parameter definition is the FunctionParameter node; the body
      // reference redirects into the mixin's Declarations scope.
      expect(
        service.definition(
          text,
          _at(text, r'$a', inContext: r'color: $a'),
        )!.range,
        _range(text, r'$a', inContext: r'mx($a'),
      );
      expect(
        service.definition(
          text,
          _at(text, r'$b', inContext: r'$b: 2px'),
        )!.range,
        _range(text, r'$b: 2px'),
      );
      // A named argument's Variable is a FunctionArgument child; upstream
      // only redirects function-call arguments, so the mixin include `$b`
      // argument has no definition and falls back to text+type highlights.
      final Position namedArg = _at(text, r'$b', inContext: r'$b: 3px');
      expect(service.definition(text, namedArg), isNull);
      expect(
        _highlightJson(service.documentHighlights(text, namedArg)),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'$b', inContext: r'mx($a, $b: 2px)'),
            ),
            'kind': 3,
          },
          <String, dynamic>{
            'range': rangeList(_range(text, r'$b', inContext: r'$b: 3px')),
            'kind': 2,
          },
        ],
      );
      expect(service.definition(text, namedArg), isNull);
    });

    test('function calls resolve @function and named arguments redirect into '
        'the function body scope', () {
      const String text =
          r'''@function fn($x, $y: 2px) {
  @return $x * $y;
}
.a { width: fn($y: 3px, $x: 2px); }
''';
      final Range functionRange = _range(
        text,
        '@function fn(\$x, \$y: 2px) {\n  @return \$x * \$y;\n}',
      );
      final Position callName = _at(text, 'fn', inContext: r'fn($y');
      expect(service.definition(text, callName)!.range, functionRange);
      expect(
        _highlightJson(service.documentHighlights(text, callName)),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(
              _range(text, 'fn', inContext: '@function fn'),
            ),
            'kind': 3,
          },
          <String, dynamic>{
            'range': rangeList(_range(text, 'fn', inContext: r'fn($y')),
            'kind': 2,
          },
        ],
      );
      // Named argument variables are direct FunctionArgument children of the
      // call's Function node, so they resolve the called function's parameters.
      expect(
        service.definition(
          text,
          _at(text, r'$y', inContext: r'fn($y'),
        )!.range,
        _range(text, r'$y: 2px'),
      );
      expect(
        service.definition(
          text,
          _at(text, r'$x', inContext: r'fn($y: 3px, $x'),
        )!.range,
        _range(text, r'$x', inContext: '@function fn(\$x'),
      );
      // Body references resolve the parameters (FunctionParameter nodes).
      expect(
        service.definition(
          text,
          _at(text, r'$y', inContext: '@return \$x * \$y'),
        )!.range,
        _range(text, r'$y: 2px'),
      );
      expect(
        _highlightJson(
          service.documentHighlights(
            text,
            _at(text, r'$y', inContext: '@return \$x * \$y'),
          ),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'$y', inContext: r'fn($x, $y: 2px)'),
            ),
            'kind': 3,
          },
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'$y', inContext: '@return \$x * \$y'),
            ),
            'kind': 2,
          },
          <String, dynamic>{
            'range': rangeList(_range(text, r'$y', inContext: r'$y: 3px')),
            'kind': 2,
          },
        ],
      );
    });

    test('@for / @each bindings live in the loop body scope', () {
      const String text =
          r'''@for $i from 1 through 3 {
  .item-#{$i} { width: $i * 1px; }
}
@each $k, $v in $items {
  .#{$k} { color: $v; }
}
''';
      final Range forVariable = _range(text, r'$i', inContext: r'@for $i');
      final Range eachK = _range(text, r'$k', inContext: r'@each $k');
      final Range eachV = _range(text, r'$v', inContext: r'@each $k, $v');
      // The loop variable node itself is the definition range.
      expect(
        service.definition(
          text,
          _at(text, r'$i', inContext: 'width: \$i'),
        )!.range,
        forVariable,
      );
      expect(
        service.definition(
          text,
          _at(text, r'$i', inContext: '#{\$i}'),
        )!.range,
        forVariable,
      );
      expect(
        service.definition(
          text,
          _at(text, r'$k', inContext: '#{\$k}'),
        )!.range,
        eachK,
      );
      expect(
        service.definition(
          text,
          _at(text, r'$v', inContext: 'color: \$v'),
        )!.range,
        eachV,
      );
      // The bindings are only registered in the body Declarations scope: the
      // header variable itself and the `in $items` list have no definition.
      expect(
        service.definition(text, _at(text, r'$i', inContext: r'@for $i')),
        isNull,
      );
      expect(
        service.definition(text, _at(text, r'$k', inContext: r'@each $k')),
        isNull,
      );
      expect(
        service.definition(
          text,
          _at(text, r'$items', inContext: 'in \$items'),
        ),
        isNull,
      );
      expect(
        _highlightJson(
          service.documentHighlights(
            text,
            _at(text, r'$i', inContext: 'width: \$i'),
          ),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, r'$i', inContext: '#{\$i}')),
            'kind': 2,
          },
          <String, dynamic>{
            'range': rangeList(_range(text, r'$i', inContext: 'width: \$i')),
            'kind': 2,
          },
        ],
      );
      // A control statement node itself highlights as the whole statement.
      expect(
        service.documentHighlights(text, _at(text, '@for')),
        hasLength(1),
      );
      expect(
        service.documentHighlights(text, _at(text, '@for')).first.range,
        _range(
          text,
          '@for \$i from 1 through 3 {\n  .item-#{\$i} { width: \$i * 1px; }\n}',
        ),
      );
    });

    test('@extend targets resolve rule symbols and exclude !optional', () {
      const String text =
          r'''.a { color: red; }
.b { @extend .a !optional; }
''';
      const String target = r'@extend .a';
      final Range ruleSelector = _range(text, '.a', inContext: '.a { color');
      final Range targetSelector = _range(text, '.a', inContext: target);
      expect(
        service.definition(text, _at(text, '.a', inContext: target))!.range,
        ruleSelector,
      );
      expect(
        _highlightJson(
          service.documentHighlights(
            text,
            _at(text, '.a', inContext: '.a { color'),
          ),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{'range': rangeList(ruleSelector), 'kind': 3},
          <String, dynamic>{'range': rangeList(targetSelector), 'kind': 2},
        ],
      );
      expect(
        service.prepareRename(text, _at(text, '.a', inContext: target)),
        targetSelector,
      );
      final List<CssTextEdit> edits = service.rename(
        text,
        _at(text, '.a', inContext: target),
        'renamed',
      );
      expect(edits, hasLength(2));
      expect(edits.first.range, ruleSelector);
      expect(edits.last.range, targetSelector);
      expect(edits.every((CssTextEdit e) => e.newText == 'renamed'), isTrue);
    });

    test('interpolation promotes to its parent; variable refs inside resolve '
        'the declaration', () {
      const String text =
          r'''$name: item;
.#{$name} { color: $name; }
''';
      final Range declarationRange = _range(text, r'$name: item');
      expect(
        service.definition(
          text,
          _at(text, r'$name', inContext: r'#{$name}'),
        )!.range,
        declarationRange,
      );
      expect(
        service.definition(
          text,
          _at(text, r'$name', inContext: 'color: \$name'),
        )!.range,
        declarationRange,
      );
      // At the interpolation opener the node is the Interpolation (tied with
      // the wrapping Identifier, later pre-order wins); findSymbolFromNode
      // promotes it to the Identifier, whose parent selector makes it a Rule
      // lookup. No rule named `#{$name}` exists, so it falls back to the
      // interpolation node itself.
      expect(
        _highlightJson(
          service.documentHighlights(
            text,
            _at(text, '#', inContext: r'.#{$name}'),
          ),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, r'#{$name}')),
            'kind': 2,
          },
        ],
      );
      // Highlights at the declaration name include the interpolation and the
      // body reference; the declaration is Write, references are Read.
      expect(
        _highlightJson(
          service.documentHighlights(
            text,
            _at(text, r'$name', inContext: r'$name: item'),
          ),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'$name', inContext: r'$name: item'),
            ),
            'kind': 3,
          },
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'$name', inContext: r'#{$name}'),
            ),
            'kind': 2,
          },
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'$name', inContext: 'color: \$name'),
            ),
            'kind': 2,
          },
        ],
      );
    });

    test('@use aliases resolve module qualifiers; with() configuration '
        'variables pair with module members but have no definition', () {
      const String text =
          r'''@use "theme" as t;
@use "math" as m with ($primary: red);
.a { color: t.$primary; width: m.div(1px, 2px); }
''';
      // The `as` identifier is a Module reference type; module symbols are
      // never registered, so both sides fall back to text+type highlights.
      final Position aliasT = _at(text, 't', inContext: 'as t');
      expect(service.definition(text, aliasT), isNull);
      expect(
        _highlightJson(service.documentHighlights(text, aliasT)),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, 't', inContext: 'as t')),
            'kind': 2,
          },
          <String, dynamic>{
            'range': rangeList(
              _range(text, 't', inContext: 't.\$primary'),
            ),
            'kind': 2,
          },
        ],
      );
      // `with ($primary: red)` creates a ModuleConfiguration Variable that
      // pairs with the `t.$primary` member Variable in document highlights.
      final Position configVariable = _at(
        text,
        r'$primary',
        inContext: r'with ($primary',
      );
      final Position memberVariable = _at(
        text,
        r'$primary',
        inContext: r't.$primary',
      );
      expect(service.definition(text, configVariable), isNull);
      expect(service.definition(text, memberVariable), isNull);
      final List<Map<String, dynamic>> expectedVariables =
          <Map<String, dynamic>>[
            <String, dynamic>{
              'range': rangeList(
                _range(text, r'$primary', inContext: r'with ($primary'),
              ),
              'kind': 2,
            },
            <String, dynamic>{
              'range': rangeList(
                _range(text, r'$primary', inContext: r't.$primary'),
              ),
              'kind': 2,
            },
          ];
      expect(
        _highlightJson(service.documentHighlights(text, configVariable)),
        expectedVariables,
      );
      expect(
        _highlightJson(service.documentHighlights(text, memberVariable)),
        expectedVariables,
      );
      // The module function member's identifier is still a Function-typed
      // Identifier but has no symbol, so it highlights itself.
      expect(
        _highlightJson(
          service.documentHighlights(text, _at(text, 'div', inContext: 'm.div')),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, 'div', inContext: 'm.div')),
            'kind': 2,
          },
        ],
      );
    });

    test('nested properties map NestedProperties > Declarations; the brace '
        'hides highlights', () {
      const String text =
          r'''.a {
  font: {
    family: serif;
  }
}
''';
      final Position brace = _at(text, '{', inContext: 'font: {');
      expect(service.definition(text, brace), isNull);
      expect(service.documentHighlights(text, brace), isEmpty);
      expect(service.prepareRename(text, brace), isNull);
      // The nested declaration's property identifier falls back to text+type
      // highlights (only the `family` Identifier).
      expect(
        _highlightJson(
          service.documentHighlights(text, _at(text, 'family')),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, 'family')),
            'kind': 2,
          },
        ],
      );
      // The nested declaration node itself highlights its whole text.
      expect(
        service.documentHighlights(
          text,
          _at(text, ':', inContext: 'family:'),
        ),
        hasLength(1),
      );
    });

    test('@media features and @supports condition declarations expose the '
        'upstream prelude identifiers', () {
      const String text =
          r'''@media screen and (min-width: 1px) { .m { color: red; } }
@supports (display: grid) { .s { display: grid; } }
''';
      // MediaCondition > MediaFeature: `min-width` Identifier only.
      expect(
        _highlightJson(
          service.documentHighlights(text, _at(text, 'min-width')),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, 'min-width')),
            'kind': 2,
          },
        ],
      );
      // `screen` identifier also appears as the MediaQuery identifier; no
      // other `screen` identifier exists, so it highlights itself.
      expect(
        _highlightJson(
          service.documentHighlights(text, _at(text, 'screen')),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, 'screen')),
            'kind': 2,
          },
        ],
      );
      // `display` appears twice: the supports condition declaration property
      // and the rule body declaration property.
      expect(
        _highlightJson(
          service.documentHighlights(
            text,
            _at(text, 'display', inContext: '@supports (display'),
          ),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(
              _range(text, 'display', inContext: '@supports (display'),
            ),
            'kind': 2,
          },
          <String, dynamic>{
            'range': rangeList(
              _range(text, 'display', inContext: '{ display: grid; }'),
            ),
            'kind': 2,
          },
        ],
      );
      // `grid` appears in both supports condition value and body value.
      expect(
        _highlightJson(
          service.documentHighlights(
            text,
            _at(text, 'grid', inContext: '@supports (display: grid)'),
          ),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(
              _range(text, 'grid', inContext: '@supports (display: grid)'),
            ),
            'kind': 2,
          },
          <String, dynamic>{
            'range': rangeList(
              _range(text, 'grid', inContext: '{ display: grid; }'),
            ),
            'kind': 2,
          },
        ],
      );
    });
  });

  group('LESS navigation semantics', () {
    final CssLanguageService service = _service('less');

    test('variables resolve the whole declaration and respect declaration '
        'scopes', () {
      const String text =
          r'''@c: red;
.a {
  @c: blue;
  color: @c;
}
.b { color: @c; }
''';
      expect(
        service.definition(
          text,
          _at(text, r'@c', inContext: 'color: @c;', occurrence: 1),
        )!.range,
        _range(text, r'@c: blue'),
      );
      expect(
        service.definition(
          text,
          _at(text, r'@c', inContext: 'color: @c;', occurrence: 2),
        )!.range,
        _range(text, r'@c: red'),
      );
      expect(
        _highlightJson(
          service.documentHighlights(
            text,
            _at(text, r'@c', inContext: 'color: @c;', occurrence: 1),
          ),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, r'@c', inContext: r'@c: blue')),
            'kind': 3,
          },
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'@c', inContext: 'color: @c;', occurrence: 1),
            ),
            'kind': 2,
          },
        ],
      );
    });

    test('mixin references resolve the whole MixinDeclaration; argument-less '
        'references carry [Mixin, Rule]', () {
      const String text =
          r'''.mx(@a; @b: 2px) {
  color: @a;
  border: @b;
}
.a { .mx(1px; @b: 3px); }
.b { .mx(1px); }
''';
      final Range mixinRange = _range(
        text,
        '.mx(@a; @b: 2px) {\n  color: @a;\n  border: @b;\n}',
      );
      final Position withArgs = _at(text, '.mx', inContext: '.mx(1px;');
      final Position noArgsName = _at(text, '.mx', inContext: '.mx(1px);');
      expect(service.definition(text, withArgs)!.range, mixinRange);
      expect(service.definition(text, noArgsName)!.range, mixinRange);
      final List<Map<String, dynamic>> expectedHighlights =
          <Map<String, dynamic>>[
            <String, dynamic>{
              'range': rangeList(_range(text, '.mx', inContext: '.mx(')),
              'kind': 3,
            },
            <String, dynamic>{
              'range': rangeList(
                _range(text, '.mx', inContext: '.mx(1px;'),
              ),
              'kind': 2,
            },
            <String, dynamic>{
              'range': rangeList(
                _range(text, '.mx', inContext: '.mx(1px);'),
              ),
              'kind': 2,
            },
          ];
      expect(
        _highlightJson(service.documentHighlights(text, withArgs)),
        expectedHighlights,
      );
      // Argument-less references add the Rule reference type, so they resolve
      // a rule symbol of the same name when one exists; they still resolve the
      // mixin identifier here (Mixin is listed first).
      expect(
        _highlightJson(service.documentHighlights(text, noArgsName)),
        expectedHighlights,
      );
      // Parameters resolve in the mixin body scope (FunctionParameter nodes).
      expect(
        service.definition(
          text,
          _at(text, r'@a', inContext: 'color: @a'),
        )!.range,
        _range(text, r'@a', inContext: '.mx(@a'),
      );
      expect(
        service.definition(
          text,
          _at(text, r'@b', inContext: 'border: @b'),
        )!.range,
        _range(text, r'@b: 2px'),
      );
      // A named argument in a mixin reference is a FunctionArgument child of
      // a MixinReference (not a Function), so it has no definition and
      // falls back to text+type highlights.
      final Position namedArg = _at(text, r'@b', inContext: r'@b: 3px');
      expect(service.definition(text, namedArg), isNull);
      expect(
        _highlightJson(service.documentHighlights(text, namedArg)),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'@b', inContext: r'@b: 2px'),
            ),
            'kind': 3,
          },
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'@b', inContext: 'border: @b'),
            ),
            'kind': 2,
          },
          <String, dynamic>{
            'range': rangeList(_range(text, r'@b', inContext: r'@b: 3px')),
            'kind': 2,
          },
        ],
      );
    });

    test('argument-less `.mx` references resolve the mixin too', () {
      const String text =
          r'''.mx() { color: red; }
.a { .mx(); }
.b { .mx; }
''';
      final Range mixinRange = _range(text, '.mx() { color: red; }');
      expect(
        service.definition(text, _at(text, '.mx', inContext: '.a { .mx()'))!
            .range,
        mixinRange,
      );
      expect(
        service.definition(text, _at(text, '.mx', inContext: '.b { .mx;'))!
            .range,
        mixinRange,
      );
      expect(
        _highlightJson(
          service.documentHighlights(
            text,
            _at(text, '.mx', inContext: '.b { .mx;'),
          ),
        ),
        hasLength(3),
      );
    });

    test('namespace references span the whole chain and keep a namespace '
        'Nodelist', () {
      const String text =
          r'''#ns { .m(@a) { color: @a; } }
.a { #ns > .m(1px); }
''';
      // Positions inside the namespace chain resolve the MixinReference node
      // itself (no symbol), highlighting its whole `#ns > .m(1px)` range.
      expect(
        service.documentHighlights(
          text,
          _at(text, '>', inContext: '#ns > .m'),
        ).single.range,
        _range(text, r'#ns > .m(1px)'),
      );
      // The `#ns` namespace Identifier is a Mixin-typed Identifier with no
      // symbol; it highlights itself.
      expect(
        _highlightJson(
          service.documentHighlights(
            text,
            _at(text, '#ns', inContext: '#ns > .m'),
          ),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, '#ns', inContext: '#ns > .m')),
            'kind': 2,
          },
        ],
      );
      // `#ns` as a rule selector is an IdentifierSelector, so there is no
      // definition for it in the namespace reference either.
      expect(
        service.definition(text, _at(text, '#ns', inContext: '#ns > .m')),
        isNull,
      );
      // The nested `.m(@a)` mixin symbol lives in the `#ns` rule's body
      // Declarations scope, not the top-level `.a` scope, so the reference
      // has no definition; highlights pair the declaration identifier with
      // the reference identifier.
      expect(
        service.definition(text, _at(text, '.m', inContext: '> .m(')),
        isNull,
      );
      expect(
        _highlightJson(
          service.documentHighlights(
            text,
            _at(text, '.m', inContext: '> .m('),
          ),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, '.m', inContext: '.m(@a)')),
            'kind': 3,
          },
          <String, dynamic>{
            'range': rangeList(_range(text, '.m', inContext: '> .m(')),
            'kind': 2,
          },
        ],
      );
    });

    test('mixin guards map LessGuard > Nodelist > GuardCondition > Expression',
        () {
      const String text =
          r'''.m(@a) when (@a > 0) { color: @a; }
.a { .m(1px); }
''';
      // At `when` the LessGuard node is selected; its parent MixinDeclaration
      // makes the highlight a Write over `when (@a > 0)`.
      expect(
        _highlightJson(service.documentHighlights(text, _at(text, 'when'))),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, 'when (@a > 0)')),
            'kind': 3,
          },
        ],
      );
      // Guard conditions are not in the body scope: `@a` in the guard has no
      // definition; its highlights pair the parameter name, the guard
      // reference and the body reference (all Variable nodes of the same
      // text).
      final Position guardVariable = _at(
        text,
        r'@a',
        inContext: '(@a > 0)',
      );
      expect(service.definition(text, guardVariable), isNull);
      expect(
        _highlightJson(service.documentHighlights(text, guardVariable)),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, r'@a', inContext: '.m(@a)')),
            'kind': 3,
          },
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'@a', inContext: '(@a > 0)'),
            ),
            'kind': 2,
          },
          <String, dynamic>{
            'range': rangeList(
              _range(text, r'@a', inContext: 'color: @a'),
            ),
            'kind': 2,
          },
        ],
      );
      // The parameter definition still resolves from the body reference.
      expect(
        service.definition(
          text,
          _at(text, r'@a', inContext: 'color: @a'),
        )!.range,
        _range(text, r'@a', inContext: '.m(@a)'),
      );
    });

    test('lookups build the upstream `@map[key` Variable and plain key node '
        'instead of linking to the map variable', () {
      const String text =
          r'''@map: { key: value; };
.a { color: @map[key]; }
''';
      final Range mapDeclaration = _range(text, r'@map: { key: value; }');
      // The lookup Variable text is `@map[key` (closing `]` excluded), so it
      // does not match the `@map` symbol: no definition, and its highlight is
      // the lookup Variable range itself.
      final Position lookup = _at(text, r'@map', inContext: r'@map[key]');
      expect(service.definition(text, lookup), isNull);
      expect(
        service.documentHighlights(text, lookup).single.range,
        _range(text, r'@map[key', length: r'@map[key'.length),
      );
      // The lookup variable's own declaration still resolves normally.
      expect(
        service.definition(text, _at(text, r'@map', inContext: r'@map: {'))!
            .range,
        mapDeclaration,
      );
      // The key identifier is a plain Identifier under `Node`; it highlights
      // together with the map's `key` property Identifier.
      final Position keyIdentifier = _at(
        text,
        'key',
        inContext: r'@map[key]',
      );
      expect(service.definition(text, keyIdentifier), isNull);
      expect(
        _highlightJson(service.documentHighlights(text, keyIdentifier)),
        <Map<String, dynamic>>[
          <String, dynamic>{
            'range': rangeList(_range(text, 'key', inContext: 'key: value')),
            'kind': 2,
          },
          <String, dynamic>{
            'range': rangeList(_range(text, 'key', inContext: r'@map[key]')),
            'kind': 2,
          },
        ],
      );
    });

    test('selector-level :extend targets resolve rule symbols', () {
      const String text =
          r'''.foo { color: red; }
.bar:extend(.foo) { color: blue; }
''';
      final Range ruleSelector = _range(text, '.foo', inContext: '.foo {');
      final Range target = _range(text, '.foo', inContext: ':extend(.foo)');
      // At the dot of the extend target the node is the LESS ClassSelector,
      // whose parent chain (SimpleSelector > Selector) makes it a Rule
      // reference.
      expect(
        service.definition(
          text,
          _at(text, '.foo', inContext: ':extend(.foo)'),
        )!.range,
        ruleSelector,
      );
      expect(
        _highlightJson(
          service.documentHighlights(text, _at(text, '.foo', inContext: '.foo {')),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{'range': rangeList(ruleSelector), 'kind': 3},
          <String, dynamic>{'range': rangeList(target), 'kind': 2},
        ],
      );
      expect(
        service.prepareRename(
          text,
          _at(text, '.foo', inContext: ':extend(.foo)'),
        ),
        target,
      );
    });

    test('block-level &:extend targets resolve rule symbols', () {
      const String text =
          r'''.foo { color: red; }
.qux { &:extend(.foo); }
''';
      final Range ruleSelector = _range(text, '.foo', inContext: '.foo {');
      final Range target = _range(text, '.foo', inContext: '&:extend(.foo)');
      final Range reference = _range(text, '&:extend(.foo)');
      // LESS `_parseExtend` builds `ExtendsReference > Nodelist > Selector >
      // SimpleSelector` for the block-level statement, so the target `.foo`
      // resolves the `.foo` rule symbol like the selector-level form.
      expect(
        service.definition(
          text,
          _at(text, '.foo', inContext: '&:extend(.foo)'),
        )!.range,
        ruleSelector,
      );
      expect(
        _highlightJson(
          service.documentHighlights(text, _at(text, '.foo', inContext: '.foo {')),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{'range': rangeList(ruleSelector), 'kind': 3},
          <String, dynamic>{'range': rangeList(target), 'kind': 2},
        ],
      );
      expect(
        service.prepareRename(
          text,
          _at(text, '.foo', inContext: '&:extend(.foo)'),
        ),
        target,
      );
      // Positions on `&:extend(` itself highlight/rename the whole
      // ExtendsReference span (upstream `getHighlightKind` = Read).
      expect(
        _highlightJson(
          service.documentHighlights(
            text,
            _at(text, '&', inContext: '&:extend(.foo)'),
          ),
        ),
        <Map<String, dynamic>>[
          <String, dynamic>{'range': rangeList(reference), 'kind': 2},
        ],
      );
    });
  });

  // -------------------------------------------------------------------------
  // API shape + reference bookkeeping.
  // -------------------------------------------------------------------------

  group('SCSS / LESS navigation API surface and oracle bookkeeping', () {
    test('null results outside the AST / in comments and unknown language '
        'fallback', () {
      const String scss = r'''// c
$c: red;
''';
      final CssLanguageService service = _service('scss');
      expect(service.definition(scss, const Position(1, 2)), isNull);
      expect(service.documentHighlights(scss, const Position(1, 2)), isEmpty);
      expect(service.prepareRename(scss, const Position(1, 2)), isNull);
      expect(service.rename(scss, const Position(1, 2), 'x'), isEmpty);
      expect(
        service.definition(scss, const Position(2, 1))!.range,
        _range(scss, r'$c: red'),
      );
      expect(service.definition('', const Position(1, 1)), isNull);
      // Unknown language ids keep the CSS parser (documented fallback).
      final CssLanguageService unknown = _service('plaintext');
      const String css = '.a { color: red; }\n.a { color: blue; }\n';
      expect(
        unknown.definition(css, const Position(2, 1))?.range,
        Range(1, 1, 1, 3),
      );
    });

    test('locations are document-local and highlights carry LSP kinds', () {
      const String text =
          r'''$c: red;
.a { color: $c; }
''';
      final CssLanguageService service = _service('scss');
      final CssLocation definition = service.definition(
        text,
        _at(text, r'$c', inContext: r'color: $c'),
      )!;
      expect(definition.uri, isNull);
      expect(definition.range, _range(text, r'$c: red'));
      final List<CssDocumentHighlight> highlights = service.documentHighlights(
        text,
        _at(text, r'$c', inContext: r'color: $c'),
      );
      expect(highlights, hasLength(2));
      expect(highlights.first.kind, CssDocumentHighlightKind.write);
      expect(highlights.last.kind, CssDocumentHighlightKind.read);
      expect(highlights.first.kind.lspValue, 3);
      expect(highlights.last.kind.lspValue, 2);
    });

    test('reference covers the declared language / fixture inventory', () {
      final Map<String, dynamic> meta =
          reference['meta'] as Map<String, dynamic>;
      expect(meta['cssLanguageServiceVersion'], '6.2.14');
      expect(meta['monacoVersion'], '0.57.0');
      expect(meta['captureScript'], 'tools/capture_scss_less_navigation.mjs');
      expect(meta['renameTo'], navigationRenameTo);
      expect((meta['notes'] as List<dynamic>), isNotEmpty);

      expect(fixtures, hasLength(34));
      final List<Map<String, dynamic>> covered = fixtures
          .where((Map<String, dynamic> f) => f['covered'] == true)
          .toList();
      final List<Map<String, dynamic>> deviations = fixtures
          .where((Map<String, dynamic> f) => f['covered'] == false)
          .toList();
      expect(covered, hasLength(34));
      expect(deviations, isEmpty);
      for (final Map<String, dynamic> fixture in covered) {
        expect(fixture.containsKey('note'), isFalse);
      }
      expect(
        fixtures.map((Map<String, dynamic> f) => f['name']).toSet(),
        hasLength(34),
        reason: 'fixture names must be unique',
      );
      int css = 0;
      int scss = 0;
      int less = 0;
      int totalCases = 0;
      for (final Map<String, dynamic> fixture in fixtures) {
        switch (fixture['language']) {
          case 'css':
            css++;
          case 'scss':
            scss++;
          case 'less':
            less++;
        }
        final List<List<int>> positions =
            (fixture['positions'] as List<dynamic>)
                .map(
                  (dynamic p) => (p as List<dynamic>).cast<int>().toList(),
                )
                .toList();
        final List<dynamic> cases = fixture['cases'] as List<dynamic>;
        totalCases += cases.length;
        expect(
          cases,
          hasLength(positions.length),
          reason: 'one captured case per position for ${fixture['name']}',
        );
        for (int i = 0; i < cases.length; i++) {
          final Map<String, dynamic> c = cases[i] as Map<String, dynamic>;
          expect(c['position'], positions[i]);
        }
        // Every captured 1-based position must be inside its source line.
        final List<String> lines = (fixture['text'] as String).split('\n');
        for (final List<int> position in positions) {
          final int line = position[0];
          final int column = position[1];
          expect(line, inInclusiveRange(1, lines.length));
          expect(column, lessThanOrEqualTo(lines[line - 1].length));
        }
      }
      expect(totalCases, 2961);
      expect(css, 3);
      expect(scss, 19);
      expect(less, 12);
    });
  });
}
