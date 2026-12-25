// Upstream-derived tests for SCSS/LESS completion
// (`vscode-css-languageservice@6.2.14` `scssCompletion.js` /
// `lessCompletion.js` + the shared `cssCompletion.js` engine).
//
// The reference cases in `reference/upstream_css_reference.json`
// (`scssCompletion` / `lessCompletion`, captured by
// `tools/capture_upstream.mjs` with `getSCSSLanguageService` /
// `getLESSLanguageService`, configured like Monaco's CSS worker) are the
// item-by-item oracle: labels, kinds, textEdit/insertText, sortTexts,
// details, documentation samples, `isIncomplete` and `itemDefaults`.
//
// These tests pin the residual `getTermProposals` surface:
//   * SCSS `$name` / LESS `@name` variable proposals at declaration values,
//     after declaration colons (only variables), scope shadows and the
//     `argument from '<mixin>'` detail; complete variable references yield no
//     items upstream while an empty `$` / `@` falls back to declaration-value
//     proposals or the variable-prefix fallback past the last parsed node;
//   * SCSS `#{...}` / LESS `@{...}` interpolation in values / selectors /
//     property names;
//   * SCSS `@mixin`/`@include`, `@function` and LESS `.mixin()`/`#mixin()`
//     reference proposals (`makeTermProposal`: sortText `y`, parameter
//     snippets) and user `@function` declaration symbols;
//   * SCSS built-in functions (`createFunctionProposals`: escaped
//     `\\$name: ${n:default}` snippet tab stops, sortText `z`), SCSS/LESS
//     color functions, SCSS selector functions, SCSS at-directives and module
//     loaders, and the SCSS/LESS property / top-level / selector lists.
//   * SCSS `@for` / `@each` loop bindings (`cssSymbolScope.js` `ScopeBuilder`
//     `NodeType.For` / `NodeType.Each`): variables registered in the body
//     `Declarations` scope with no documentation, inner shadows outer, nested
//     loops chain scopes, bindings are not visible after the loop;
//   * SCSS `@use` / `@forward` string-literal import paths
//     (`scssCompletion.js` `getCompletionForImportPath` over
//     `scssModuleBuiltIns`): the seven `sass:*` modules as `kind: module` with
//     single-quoted `textEdit` over the literal range, plus the upstream
//     absence of module-member completion (`math.|` is the plain declaration
//     value list).
//   * SCSS `@include ... using (...)` / `@include ... { ... }` content blocks
//     (`MixinContentDeclaration`): `using` parameters are scope variables in
//     the content block without `argument from` detail, nested content blocks
//     chain scopes, and `@content(...)` call arguments yield no items.
//   * wave131: CSS/SCSS/LESS `@import` string-literal and `url(...)` import
//     paths (`isImportPathParent(Import)` -> participant-only
//     `getCompletionForImportPath` / `getCompletionForUriLiteralValue`, so
//     the upstream list is empty; `@import |;` and media preambles are the
//     top-level list; SCSS parses comma-separated literals, CSS/LESS only the
//     first); SCSS `@include module.mixin` (module qualifier dropped from
//     proposals, replace range covers the module-qualified word, `m.|` emits
//     `css-identifierexpected` and still proposes in-scope mixins);
//     interpolation embedded in arbitrary identifiers (SCSS
//     properties/values/selectors, LESS selector names) and `%placeholder`
//     rule symbols / `@extend` current-word replace ranges; the
//     `scssCompletionThrows` section records the two upstream `@content(...)`
//     calls that throw `func.getIdentifier is not a function`; wave151 makes
//     `CssCompletion.complete` throw `CssCompletionException` with the same
//     message at exactly those argument offsets (the port now matches the
//     upstream crash). Wave154 ports the non-throwing completion *inside*
//     complete `@content` arguments (interpolation variables / `var()`
//     custom properties) — see `css_scss_less_wave154_completion_test.dart`.
//   * wave133: LESS `@{...}` in declaration values (`width: foo-@{x|}`,
//     `width: @{x|}`): the expression ends before the interpolation and the
//     declaration-block missing-semicolon resync skips it up to the next
//     `;` / `}` (an interpolation `}` with no `;` closes the block), so a
//     cursor inside `@{...}` proposes the preceding declaration's value list
//     (current word replace range) rather than the property list. Empty
//     `@content(|)` / `@content()|` / `@content( | )` arguments yield no
//     items upstream (no throw); only a complete variable/literal argument
//     throws (still captured in `scssCompletionThrows`; wave151 closes the
//     port's empty-list deviation there by reproducing the upstream
//     `CssCompletionException`).
//   * wave134: LESS `${...}` in declaration / variable-declaration values
//     (`width: foo-${x|}` / `width: ${x|}` mirror `@{...}`; `@y: foo-${x|}`
//     completes as a Ruleset selector list because `${x}` is parsed as a
//     selector interpolation after the missing-semicolon recovery; a bare
//     `${x}` variable value fails `_parseExpr` and consumes to EOF, yielding
//     no items), plus SCSS/LESS `//` line-comment completion (a cursor on the
//     line after a line comment completes declarations/selectors, a value
//     cursor before a hanging `//` comment proposes the value list, and a
//     cursor inside a trailing comment falls back to the property/top-level
//     list).
//
// The parity group compares every captured item field-by-field. The
// semantics group covers offsets/behaviours the captured samples do not spell
// out.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

import 'css_test_support.dart';

void main() {
  final CssLanguageService scssService =
      CssLanguageService(languageId: 'scss');
  final CssLanguageService lessService = CssLanguageService(languageId: 'less');

  group('SCSS completion parity with upstream reference', () {
    for (final Map<String, dynamic> entry in referenceScssCompletionCases()) {
      _addParityTest(scssService, entry);
    }
  });

  group('LESS completion parity with upstream reference', () {
    for (final Map<String, dynamic> entry in referenceLessCompletionCases()) {
      _addParityTest(lessService, entry);
    }
  });

  group('SCSS/LESS completion documentation samples', () {
    for (final String section in <String>['scssCompletion', 'lessCompletion']) {
      final CssLanguageService service =
          section == 'scssCompletion' ? scssService : lessService;
      final List<Map<String, dynamic>> cases =
          referenceLanguageCompletionCases(section);
      for (final Map<String, dynamic> sample
          in referenceLanguageCompletionDocumentationSamples(section)) {
        test('$section ${sample['case']}: ${sample['label']}', () {
          final Map<String, dynamic> entry = cases.firstWhere(
            (Map<String, dynamic> item) => item['name'] == sample['case'],
          );
          final String text = entry['text'] as String;
          final List<int> position =
              (entry['position'] as List<dynamic>).cast<int>();
          final CssCompletionList list = service.completion(
            text,
            Position(position[0], position[1]),
          );
          final List<CssCompletionItem> matching = <CssCompletionItem>[
            for (final CssCompletionItem item in list.items)
              if (item.label == sample['label']) item,
          ];
          expect(
            matching,
            isNotEmpty,
            reason: 'no item labelled ${sample['label']}',
          );
          // Some SCSS/LESS labels collide between functions and colors/values
          // (`red`, `green`, `tan`, ...): the sample is matched if any item
          // with the label carries the documented text.
          final bool documented = matching.any(
            (CssCompletionItem item) =>
                _documentationMatches(item.documentation, sample['documentation']),
          );
          expect(
            documented,
            isTrue,
            reason: '${sample['case']}/${sample['label']} documentation: '
                'expected ${sample['documentation']}, got '
                '${matching.map((CssCompletionItem i) => i.documentation?.value).toList()}',
          );
        });
      }
    }
  });

  group('SCSS variable completion semantics', () {
    CssCompletionList completeMarked(String marked) {
      final int index = marked.indexOf('|');
      final String text =
          marked.substring(0, index) + marked.substring(index + 1);
      final String before = marked.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      return scssService.completion(text, Position(line, column));
    }

    List<String> labels(CssCompletionList list) =>
        list.items.map((CssCompletionItem item) => item.label).toList();

    CssCompletionItem item(CssCompletionList list, String label) =>
        list.items.firstWhere((CssCompletionItem item) => item.label == label);

    test(r'an empty `$` at a declaration value proposes variables + terms', () {
      final CssCompletionList list = completeMarked(
        r'$color: red; $size: 12px; a { color: $| }',
      );
      final List<String> all = labels(list);
      // Upstream order: color functions, named colors, CSS-wide, var()/calc(),
      // then `$` variables (getVariableProposals) and SCSS built-ins
      // (getTermProposals).
      final int colorIndex = all.indexOf(r'$color');
      final int sizeIndex = all.indexOf(r'$size');
      final int unquoteIndex = all.indexOf('unquote');
      expect(colorIndex, greaterThan(0));
      expect(sizeIndex, colorIndex + 1);
      expect(unquoteIndex, sizeIndex + 1);
      expect(list.items.last.label, 'call');
      final CssCompletionItem color = item(list, r'$color');
      expect(color.kind, CssCompletionItemKind.color);
      expect(color.sortText, 'z');
      expect(color.documentation?.isMarkdown, isFalse);
      expect(color.documentation?.value, 'red');
      expect(color.textEdit?.range, Range(1, 38, 1, 39));
      expect(color.textEdit?.newText, r'$color');
      final CssCompletionItem size = item(list, r'$size');
      expect(size.kind, CssCompletionItemKind.variable);
      expect(size.documentation?.value, '12px');
      expect(size.sortText, 'z');
    });

    test('variables shadow: inner scope first, then enclosing scopes', () {
      final CssCompletionList list = completeMarked(
        r'$global: red; a { $local: blue; color: $| }',
      );
      final List<CssCompletionItem> vars = <CssCompletionItem>[
        for (final CssCompletionItem i in list.items)
          if (i.label.startsWith(r'$')) i,
      ];
      expect(vars.map((CssCompletionItem i) => i.label), <String>[
        r'$local',
        r'$global',
      ]);
      expect(vars.first.documentation?.value, 'blue');
      expect(vars.last.documentation?.value, 'red');
    });

    test('a variable declared inside one rule is not visible in another', () {
      final CssCompletionList list = completeMarked(
        r'$global: red; a { $local: blue; } b { color: $| }',
      );
      final List<CssCompletionItem> vars = <CssCompletionItem>[
        for (final CssCompletionItem i in list.items)
          if (i.label.startsWith(r'$')) i,
      ];
      expect(vars.map((CssCompletionItem i) => i.label), <String>[r'$global']);
    });

    test(r'an empty `$` after the last parsed node uses variable fallback', () {
      final CssCompletionList list = completeMarked(
        r'$color: red; $size: $|',
      );
      expect(labels(list), <String>[r'$color', r'$size']);
      expect(list.items[0].textEdit?.range, Range(1, 21, 1, 22));
      expect(list.items[1].documentation, isNull);
    });

    test('the variable fallback needs the prefix at the current word', () {
      expect(
        labels(completeMarked(r'$color: red; $size: |')),
        isEmpty,
      );
      expect(
        labels(completeMarked(r'$color: red; a { color: $col| }')),
        isEmpty,
      );
    });

    test('the first argument of var() proposes only `--` custom properties', () {
      final CssCompletionList list = completeMarked(
        r'a { --primary: red; color: var(--|) }',
      );
      expect(labels(list), <String>['--primary']);
      expect(list.items.single.textEdit?.newText, '--primary');
    });

    test('a custom property is proposed as var(--name) in SCSS', () {
      final CssCompletionList list = completeMarked(
        r'a { --primary: red; color: $| }',
      );
      final CssCompletionItem custom = item(list, '--primary');
      expect(custom.kind, CssCompletionItemKind.color);
      expect(custom.sortText, 'z');
      expect(custom.textEdit?.newText, 'var(--primary)');
      expect(custom.documentation?.value, 'red');
    });

    test('mixin parameters are proposed with argument-from detail', () {
      final CssCompletionList list = completeMarked(
        r'@mixin foo($a, $b: 1px) { color: $| }',
      );
      final List<CssCompletionItem> vars = <CssCompletionItem>[
        for (final CssCompletionItem i in list.items)
          if (i.label.startsWith(r'$')) i,
      ];
      expect(vars.map((CssCompletionItem i) => i.label), <String>[
        r'$a',
        r'$b',
      ]);
      expect(vars.first.detail, "argument from 'foo'");
      expect(vars.first.documentation, isNull);
      expect(vars.last.detail, "argument from 'foo'");
      expect(vars.last.documentation?.value, '1px');
    });

    test('mixin include proposals use makeTermProposal snippets', () {
      final CssCompletionList list = completeMarked(
        '@mixin foo(\$a, \$b: 1px) { color: red; }\na { @include | }',
      );
      expect(labels(list), <String>['foo']);
      final CssCompletionItem foo = list.items.single;
      expect(foo.kind, CssCompletionItemKind.function);
      expect(foo.sortText, 'y');
      expect(foo.detail, r'foo($a, $b)');
      expect(foo.insertTextFormat, CssInsertTextFormat.snippet);
      expect(foo.textEdit?.newText, r'foo(${1:$a}, ${2:$b})');
      expect(foo.textEdit?.range, Range(2, 14, 2, 14));
    });

    test('offsets inside mixin arguments yield no items', () {
      expect(
        labels(
          completeMarked(
            '@mixin foo(\$a, \$b: 1px) { color: red; }\na { @include foo(\$|) }',
          ),
        ),
        isEmpty,
      );
      expect(
        labels(
          completeMarked(
            '@mixin foo(\$a, \$b: 1px) { color: red; }\na { @include foo(\$a|) }',
          ),
        ),
        isEmpty,
      );
    });

    test('function declarations are proposed by getTermProposals', () {
      final CssCompletionList list = completeMarked(
        '@function fn(\$x) { \$y: 1px; @return \$x; }\n\$c: red;\na { width: \$| }',
      );
      final CssCompletionItem fn = item(list, 'fn');
      expect(fn.kind, CssCompletionItemKind.function);
      expect(fn.sortText, 'y');
      expect(fn.detail, r'fn($x)');
      expect(fn.textEdit?.newText, r'fn(${1:$x})');
      // The function body's `$y` is not visible outside it.
      expect(labels(list).where((String l) => l == r'$y'), isEmpty);
    });

    test('plain declarations are not parsed inside a @function body', () {
      // Upstream SCSS `_parseFunctionBodyDeclaration` only accepts variable
      // declarations / @return / @warn/@debug/@error / control statements.
      // With `$z: 3px;` as the last attached child, the declarations handler
      // proposes the property list (after the completed `;`), not variables.
      final CssCompletionList list = completeMarked(
        '@function fn(\$x, \$y: 2px) { \$z: 3px; color: \$|; }',
      );
      expect(list.items.first.label, '@extend');
      expect(
        list.items.where((CssCompletionItem i) => i.label == 'color'),
        isNotEmpty,
      );
      expect(
        list.items.where((CssCompletionItem i) => i.label.startsWith(r'$')),
        isEmpty,
      );
    });

    test('a completed variable reference after the colon lists only variables', () {
      // The expression handler dispatches to `getTermProposals` for a value
      // outside a Declaration (a VariableDeclaration), not variable symbols.
      final CssCompletionList list = completeMarked(r'$c: red; $z: $color|');
      expect(list.items.map((CssCompletionItem i) => i.label), isNot(contains(r'$color')));
      expect(list.items.map((CssCompletionItem i) => i.label).first, 'unquote');
    });
  });

  group('SCSS interpolation semantics', () {
    CssCompletionList completeMarked(String marked) {
      final int index = marked.indexOf('|');
      final String text =
          marked.substring(0, index) + marked.substring(index + 1);
      final String before = marked.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      return scssService.completion(text, Position(line, column));
    }

    test(r'`#{$|}` in a value behaves like an empty declaration value', () {
      final CssCompletionList list = completeMarked(
        r'$c: red; a { color: #{$|}; }',
      );
      final List<String> all =
          list.items.map((CssCompletionItem i) => i.label).toList();
      expect(all.contains(r'$c'), isTrue);
      expect(all.contains('unquote'), isTrue);
      expect(all.contains('red'), isTrue);
      expect(
        list.items.firstWhere((CssCompletionItem i) => i.label == r'$c')
            .textEdit
            ?.range,
        Range(1, 23, 1, 24),
      );
    });

    test(r'`#{$p|}` in a property name proposes the variable only', () {
      final CssCompletionList list = completeMarked(
        r'$p: color; a { #{$p|}: red; }',
      );
      expect(list.items.map((CssCompletionItem i) => i.label), <String>[
        r'$p',
      ]);
      // `$p: color` has the non-color value `color`, so `kind: variable`.
      expect(list.items.single.kind, CssCompletionItemKind.variable);
      expect(list.items.single.sortText, 'z');
      expect(list.items.single.documentation?.value, 'color');
      expect(list.items.single.textEdit?.range, Range(1, 18, 1, 20));
      expect(list.items.single.textEdit?.newText, r'$p');
    });

    test(r'`#{$|}` in selector position proposes top-level selectors', () {
      final CssCompletionList list = completeMarked(r'$c: red; #{$|}');
      final List<String> all =
          list.items.map((CssCompletionItem i) => i.label).toList();
      // SCSS selector functions first, then pseudo classes/elements and tags.
      expect(all.take(3), <String>[
        'selector-nest',
        'selector-append',
        'selector-extend',
      ]);
      expect(all.contains('div'), isTrue);
    });
  });

  group('SCSS extends / built-ins semantics', () {
    CssCompletionList completeMarked(String marked) {
      final int index = marked.indexOf('|');
      final String text =
          marked.substring(0, index) + marked.substring(index + 1);
      final String before = marked.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      return scssService.completion(text, Position(line, column));
    }

    test('@extend proposes the document rules', () {
      final CssCompletionList list = completeMarked(
        '.base { color: red; } .x { @extend | }',
      );
      expect(
        list.items.map((CssCompletionItem i) => i.label),
        <String>['.base', '.x'],
      );
      expect(list.items.every((CssCompletionItem i) =>
          i.kind == CssCompletionItemKind.function), isTrue);
    });

    test(r'SCSS built-in function snippets escape $ and fill defaults', () {
      final CssCompletionList list = completeMarked('a { width: | }');
      CssCompletionItem item(String label) => list.items.firstWhere(
            (CssCompletionItem i) => i.label == label,
          );
      final CssCompletionItem abs = item('abs');
      expect(abs.detail, r'abs($number)');
      expect(abs.textEdit?.newText, r'abs(\$number: ${1:0})');
      expect(abs.sortText, 'z');
      expect(abs.insertTextFormat, CssInsertTextFormat.snippet);
      // `percentage` is typed and filtered out for `width` restrictions
      // (length/percentage are allowed, so it stays for width).
      expect(item('percentage').textEdit?.newText,
          r'percentage(\$number: ${1:0})');
      final CssCompletionItem call = item('call');
      expect(call.detail, r'call($name, $args…)');
      expect(call.textEdit?.newText, r'call(\$name: ${1:}, \$args: ${2:}…)');
      expect(item('list-separator').textEdit?.newText,
          'list-separator(#list)');
    });

    test('SCSS at-directives are snippet items without textEdit', () {
      final CssCompletionList list = completeMarked('a { | }');
      final CssCompletionItem atIf =
          list.items.firstWhere((CssCompletionItem i) => i.label == '@if');
      expect(atIf.kind, CssCompletionItemKind.keyword);
      expect(atIf.textEdit, isNull);
      expect(atIf.insertText, '@if \${1:expr} {\n\t\$0\n}');
      expect(atIf.insertTextFormat, CssInsertTextFormat.snippet);
      expect(atIf.documentation?.isMarkdown, isFalse);
      final CssCompletionItem atExtend = list.items.firstWhere(
        (CssCompletionItem i) => i.label == '@extend',
      );
      expect(atExtend.insertText, isNull);
      expect(atExtend.insertTextFormat, isNull);
    });

    test('SCSS top level proposes module loaders before CSS at-rules', () {
      final CssCompletionList list = completeMarked('|');
      final List<String> all =
          list.items.map((CssCompletionItem i) => i.label).toList();
      expect(all.take(14).toList(), <String>[
        '@extend',
        '@at-root',
        '@debug',
        '@warn',
        '@error',
        '@if',
        '@for',
        '@each',
        '@while',
        '@mixin',
        '@include',
        '@function',
        '@use',
        '@forward',
      ]);
      final CssCompletionItem use =
          list.items.firstWhere((CssCompletionItem i) => i.label == '@use');
      expect(use.insertText, '@use \$0;');
      expect(use.insertTextFormat, CssInsertTextFormat.snippet);
      expect(use.documentation?.isMarkdown, isTrue);
      expect(use.documentation?.value, contains('[Sass documentation]'));
    });
  });

  group('SCSS control-flow and module import-path semantics', () {
    CssCompletionList completeMarked(String marked) {
      final int index = marked.indexOf('|');
      final String text =
          marked.substring(0, index) + marked.substring(index + 1);
      final String before = marked.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      return scssService.completion(text, Position(line, column));
    }

    List<String> labels(CssCompletionList list) =>
        list.items.map((CssCompletionItem item) => item.label).toList();

    CssCompletionItem item(CssCompletionList list, String label) =>
        list.items.firstWhere((CssCompletionItem item) => item.label == label);

    List<CssCompletionItem> variables(CssCompletionList list) =>
        <CssCompletionItem>[
          for (final CssCompletionItem i in list.items)
            if (i.label.startsWith(r'$')) i,
        ];

    List<String> variableLabels(CssCompletionList list) =>
        variables(list).map((CssCompletionItem i) => i.label).toList();

    test('@for binds the loop variable in the body scope without documentation', () {
      final CssCompletionList list = completeMarked(
        r'@for $i from 1 through 3 { a { width: $| } }',
      );
      expect(variableLabels(list), <String>[r'$i']);
      final CssCompletionItem binding = variables(list).single;
      expect(binding.kind, CssCompletionItemKind.variable);
      expect(binding.detail, isNull);
      expect(binding.documentation, isNull);
      expect(binding.sortText, 'z');
      expect(binding.textEdit?.newText, r'$i');
      expect(binding.textEdit?.range, Range(1, 39, 1, 40));
      // Scope variables precede the SCSS built-in function proposals, which
      // still end the list (`unquote` … `call`).
      expect(
        labels(list).indexOf(r'$i'),
        lessThan(labels(list).indexOf('unquote')),
      );
      expect(list.items.last.label, 'call');
    });

    test('@each registers every comma-separated binding in order', () {
      final CssCompletionList list = completeMarked(
        r'@each $key, $value in (a: 1, b: 2) { a { color: $| } }',
      );
      expect(variableLabels(list), <String>[r'$key', r'$value']);
      for (final CssCompletionItem binding in variables(list)) {
        expect(binding.kind, CssCompletionItemKind.variable);
        expect(binding.documentation, isNull);
        expect(binding.sortText, 'z');
        expect(binding.textEdit?.newText, binding.label);
      }
    });

    test('nested control-flow bodies chain scopes (inner binding first)', () {
      final CssCompletionList list = completeMarked(
        r'@for $i from 1 through 3 { @each $item in a, b { a { color: $| } } }',
      );
      expect(variableLabels(list), <String>[r'$item', r'$i']);
    });

    test('a map variable stays visible after the loop bindings', () {
      final CssCompletionList list = completeMarked(
        r'$map: (a: 1, b: 2); @each $key, $value in $map { a { color: $| } }',
      );
      final List<CssCompletionItem> vars = variables(list);
      expect(vars.map((CssCompletionItem i) => i.label), <String>[
        r'$key',
        r'$value',
        r'$map',
      ]);
      expect(vars[2].documentation?.value, '(a: 1, b: 2)');
      expect(vars[2].kind, CssCompletionItemKind.variable);
      expect(vars[2].sortText, 'z');
    });

    test('a loop binding shadows an outer variable only while in scope', () {
      final CssCompletionList shadowed = completeMarked(
        r'$i: red; @for $i from 1 through 3 { a { color: $| } }',
      );
      final List<CssCompletionItem> inner = variables(shadowed);
      expect(inner.map((CssCompletionItem i) => i.label), <String>[r'$i']);
      // The loop binding has no value and replaces the outer `red` (which
      // would otherwise make the item `kind: color`).
      expect(inner.single.documentation, isNull);
      expect(inner.single.kind, CssCompletionItemKind.variable);

      final CssCompletionList after = completeMarked(
        r'$i: red; @for $i from 1 through 3 { a { color: red; } } b { color: $| }',
      );
      final List<CssCompletionItem> outer = variables(after);
      expect(outer.map((CssCompletionItem i) => i.label), <String>[r'$i']);
      expect(outer.single.documentation?.value, 'red');
      expect(outer.single.kind, CssCompletionItemKind.color);
    });

    test('an inner variable declaration shadows the loop binding', () {
      final CssCompletionList list = completeMarked(
        r'$i: 1; @for $i from 1 through 3 { a { $i: 2; color: $| } }',
      );
      final CssCompletionItem binding = variables(list).single;
      expect(binding.label, r'$i');
      expect(binding.documentation?.value, '2');
      expect(binding.kind, CssCompletionItemKind.variable);
    });

    test('a loop-local variable follows the loop binding in the body scope', () {
      final CssCompletionList list = completeMarked(
        r'@for $i from 1 through 3 { $x: 1px; a { width: $| } }',
      );
      final List<CssCompletionItem> vars = variables(list);
      expect(vars.map((CssCompletionItem i) => i.label), <String>[
        r'$i',
        r'$x',
      ]);
      expect(vars[0].documentation, isNull);
      expect(vars[1].documentation?.value, '1px');
    });

    test('loop bindings are not visible outside the loop body', () {
      final CssCompletionList outside = completeMarked(
        r'@for $i from 1 through 3 { a { color: red; } } b { color: $| }',
      );
      expect(variables(outside), isEmpty);
      expect(labels(outside), contains('red'));

      final CssCompletionList secondLoop = completeMarked(
        r'@for $i from 1 through 2 { a { color: red; } } @for $j from 1 through 2 { b { width: $| } }',
      );
      expect(variableLabels(secondLoop), <String>[r'$j']);
    });

    test('a loop body completes direct declarations and #{...} interpolation', () {
      final CssCompletionList direct = completeMarked(
        r'@for $i from 1 through 3 { color: $| }',
      );
      expect(variableLabels(direct), <String>[r'$i']);
      expect(direct.items.first.label, 'red');

      final CssCompletionList interpolation = completeMarked(
        r'@for $i from 1 through 3 { a { color: #{$|} } }',
      );
      expect(variableLabels(interpolation), <String>[r'$i']);
    });

    test('a completed loop variable reference yields no items', () {
      final CssCompletionList list = completeMarked(
        r'@for $i from 1 through 3 { a { width: $i| } }',
      );
      expect(list.items, isEmpty);
    });

    test('@use and @forward string literals propose the seven sass modules', () {
      const List<String> modules = <String>[
        'sass:math',
        'sass:string',
        'sass:color',
        'sass:list',
        'sass:map',
        'sass:selector',
        'sass:meta',
      ];
      final CssCompletionList list = completeMarked('@use "|";');
      expect(labels(list), modules);
      for (final CssCompletionItem module in list.items) {
        expect(module.kind, CssCompletionItemKind.module);
        expect(module.textEdit?.range, Range(1, 6, 1, 8));
        expect(module.textEdit?.newText, "'${module.label}'");
        expect(module.insertText, isNull);
        expect(module.insertTextFormat, isNull);
        expect(module.sortText, isNull);
        expect(module.detail, isNull);
        expect(module.documentation?.isMarkdown, isTrue);
        expect(
          module.documentation?.value,
          contains('https://sass-lang.com/documentation/modules/'),
        );
      }
      final String mathDocumentation =
          item(list, 'sass:math').documentation!.value;
      expect(
        mathDocumentation,
        'Provides functions that operate on numbers.\n\n'
        '[Sass documentation](https://sass-lang.com/documentation/modules/math)',
      );
      // One service instance / one reference link: upstream appends the link
      // to its shared module table per service construction; the capture pins
      // the single-link documentation.
      expect(
        RegExp(r'\[Sass documentation\]').allMatches(mathDocumentation).length,
        1,
      );

      final CssCompletionList forward = completeMarked('@forward "|";');
      expect(labels(forward), modules);
      expect(forward.items.first.textEdit?.range, Range(1, 10, 1, 12));
    });

    test('the replacement covers the literal including its quotes', () {
      final CssCompletionList closed = completeMarked(r'@use "sass:math"|;');
      expect(labels(closed), hasLength(7));
      expect(closed.items.first.textEdit?.range, Range(1, 6, 1, 17));
      expect(closed.items.first.textEdit?.newText, "'sass:math'");

      final CssCompletionList singleQuote = completeMarked("@use '|';");
      expect(labels(singleQuote), hasLength(7));
      expect(singleQuote.items.first.textEdit?.range, Range(1, 6, 1, 8));

      final CssCompletionList unclosed = completeMarked('@use "|');
      expect(labels(unclosed), hasLength(7));
      expect(unclosed.items.first.textEdit?.range, Range(1, 6, 1, 7));

      final CssCompletionList second = completeMarked(
        '@use "sass:math"; @use "|";',
      );
      expect(second.items.first.textEdit?.range, Range(1, 24, 1, 26));
    });

    test('a cursor after the string falls back to the top-level list', () {
      final CssCompletionList list = completeMarked(r'@use "sass:math" |;');
      expect(labels(list), isNot(contains('sass:math')));
      expect(
        list.items.take(14).map((CssCompletionItem i) => i.label),
        <String>[
          '@extend',
          '@at-root',
          '@debug',
          '@warn',
          '@error',
          '@if',
          '@for',
          '@each',
          '@while',
          '@mixin',
          '@include',
          '@function',
          '@use',
          '@forward',
        ],
      );
    });

    test('there is no module-member completion upstream (math.| is a value list)', () {
      final CssCompletionList width = completeMarked(
        r'@use "sass:math"; a { width: math.| }',
      );
      expect(width.items, hasLength(96));
      expect(width.items.first.label, 'auto');
      // The replace range is the dotted word `math.` (`math` + `.`); the
      // upstream expression ends before the dangling dot.
      expect(width.items.first.textEdit?.range, Range(1, 30, 1, 35));
      expect(width.itemDefaults.editRange, Range(1, 30, 1, 35));
      // `floor` is the SCSS *global* built-in function (`floor($number)`), not
      // a `math.*` module member; no `math.*` label is ever proposed.
      expect(item(width, 'floor').detail, r'floor($number)');
      expect(labels(width), isNot(contains('math.div')));

      final CssCompletionList color = completeMarked(
        r'@use "sass:math"; a { color: math.| }',
      );
      expect(color.items, hasLength(242));
      expect(color.items.first.label, 'red');
      expect(color.items.first.kind, CssCompletionItemKind.function);

      // The dot before `;` stays in the failed Module node upstream, so no
      // value proposals are produced there.
      final CssCompletionList beforeSemicolon = completeMarked(
        r'@use "sass:math"; a { width: math.|; }',
      );
      expect(beforeSemicolon.items, isEmpty);

      // Complete module-member expressions are not `Identifier`/`NumericValue`
      // children either, so they yield no items.
      expect(
        completeMarked(r'@use "sass:math"; a { width: math.div(1, 2)| }').items,
        isEmpty,
      );
    });

    test('a dangling dot before `}` ends the expression for plain identifiers', () {
      final CssCompletionList list = completeMarked(r'a { width: foo.| }');
      expect(list.items, hasLength(96));
      expect(list.items.first.label, 'auto');
      expect(list.items.first.textEdit?.range, Range(1, 12, 1, 16));
    });

    test('@use inside a rule body is not an import path', () {
      final CssCompletionList list = completeMarked('a { @use "|"; }');
      expect(list.items, isEmpty);
    });

    test('@include ... using (...) binds parameters in the content block', () {
      final CssCompletionList list = completeMarked(
        '@mixin foo { @content; }\n'
        'a { @include foo using (\$a, \$b: 2px) { color: \$| } }',
      );
      final List<CssCompletionItem> vars = variables(list);
      expect(vars.map((CssCompletionItem i) => i.label), <String>[
        r'$a',
        r'$b',
      ]);
      // Content parameters are function parameters in a content declaration,
      // not a mixin declaration: no `argument from '<mixin>'` detail.
      expect(vars[0].documentation, isNull);
      expect(vars[0].detail, isNull);
      expect(vars[0].kind, CssCompletionItemKind.variable);
      expect(vars[1].documentation?.value, '2px');
      expect(vars[1].detail, isNull);
      expect(vars[1].kind, CssCompletionItemKind.variable);
      expect(vars[1].sortText, 'z');
      // One-based line 2, columns 47..48 (the `$` of `color: $`).
      expect(vars[1].textEdit?.range, Range(2, 47, 2, 48));
    });

    test('content parameters shadow globals; a local follows the parameters', () {
      final CssCompletionList list = completeMarked(
        r'$g: red; @mixin foo { @content; }'
        '\n'
        r'a { @include foo using ($a: 1px) { color: $| } }',
      );
      final List<CssCompletionItem> vars = variables(list);
      expect(vars.map((CssCompletionItem i) => i.label), <String>[
        r'$a',
        r'$g',
      ]);
      expect(vars[0].documentation?.value, '1px');
      expect(vars[0].kind, CssCompletionItemKind.variable);
      expect(vars[1].documentation?.value, 'red');
      expect(vars[1].kind, CssCompletionItemKind.color);

      final CssCompletionList shadowed = completeMarked(
        r'$a: red; @mixin foo { @content; }'
        '\n'
        r'a { @include foo using ($a) { color: $| } }',
      );
      final CssCompletionItem shadow = variables(shadowed).single;
      expect(shadow.label, r'$a');
      expect(shadow.documentation, isNull);
      expect(shadow.kind, CssCompletionItemKind.variable);

      final CssCompletionList local = completeMarked(
        '@mixin foo { @content; }\n'
        'a { @include foo using (\$a) { \$b: 1px; color: \$| } }',
      );
      expect(variableLabels(local), <String>[r'$a', r'$b']);
      expect(variables(local)[1].documentation?.value, '1px');
    });

    test('nested using content blocks chain scopes', () {
      final CssCompletionList list = completeMarked(
        '@mixin foo { @content; }\n'
        '@mixin bar { @content; }\n'
        'a { @include foo using (\$a) { @include bar using (\$b) { color: \$| } } }',
      );
      expect(variableLabels(list), <String>[r'$b', r'$a']);
    });

    test('a plain @include block completes as declarations without parameters', () {
      final CssCompletionList properties = completeMarked(
        '@mixin foo { @content; }\na { @include foo { | } }',
      );
      expect(properties.items, hasLength(1011));
      expect(properties.items.first.label, '@extend');

      final CssCompletionList value = completeMarked(
        '@mixin foo { @content; }\na { @include foo { color: \$| } }',
      );
      expect(value.items, hasLength(242));
      expect(variables(value), isEmpty);

      final CssCompletionList local = completeMarked(
        '@mixin foo { @content; }\na { @include foo { \$x: 1px; color: \$| } }',
      );
      expect(variableLabels(local), <String>[r'$x']);
      expect(variables(local).single.documentation?.value, '1px');
    });

    test('@content(...) calls yield no items', () {
      expect(
        completeMarked('@mixin foo { @content(\$|); }').items,
        isEmpty,
      );
      expect(
        completeMarked('@mixin foo { @content(#{\$|}); }').items,
        isEmpty,
      );
      // Empty argument lists (no arguments, whitespace, an empty positional
      // slot) are not a `FunctionArgument` node upstream: `doComplete`
      // returns no items without throwing. Only a *complete* variable/literal
      // argument reaches the crashing `getIdentifier` path (captured in
      // `scssCompletionThrows`).
      expect(
        completeMarked(r'@mixin foo { @content(|); }').items,
        isEmpty,
      );
      expect(
        completeMarked(r'@mixin foo { @content()|; }').items,
        isEmpty,
      );
      expect(
        completeMarked(r'@mixin foo { @content( | ); }').items,
        isEmpty,
      );
      expect(
        completeMarked(r'@mixin foo { @content(|, 1); }').items,
        isEmpty,
      );
      expect(
        completeMarked(r'@mixin foo { @content(1, |); }').items,
        isEmpty,
      );
      expect(
        completeMarked(r'@mixin foo($x: 1) { @content($x, |); }').items,
        isEmpty,
      );
      // A *complete* argument (variable, literal, expression, named argument,
      // function call at its first character) throws upstream
      // `func.getIdentifier is not a function`; wave151 reproduces that with
      // `CssCompletionException` (see the wave151 crash-parity group below).
      // The empty argument shapes above remain non-throwing empty lists.
    });
  });

  group('LESS variable / interpolation / mixin semantics', () {
    CssCompletionList completeMarked(String marked) {
      final int index = marked.indexOf('|');
      final String text =
          marked.substring(0, index) + marked.substring(index + 1);
      final String before = marked.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      return lessService.completion(text, Position(line, column));
    }

    List<String> labels(CssCompletionList list) =>
        list.items.map((CssCompletionItem item) => item.label).toList();

    test('an empty `@` at a declaration value proposes variables + terms', () {
      final CssCompletionList list = completeMarked(
        '@color: red; @size: 2px; a { color: @| }',
      );
      final List<String> all = labels(list);
      // LESS color functions first (getColorProposals override).
      expect(all.take(3), <String>['argb', 'hsl', 'hsla']);
      expect(all.contains('@color'), isTrue);
      expect(all.contains('@size'), isTrue);
      // getTermProposals built-ins carry sortText z.
      final CssCompletionItem abs =
          list.items.firstWhere((CssCompletionItem i) => i.label == 'abs');
      expect(abs.sortText, 'z');
      expect(abs.textEdit?.newText, r'abs($0)');
      expect(abs.detail, 'abs(number);');
      final CssCompletionItem color = list.items.firstWhere(
        (CssCompletionItem i) => i.label == '@color',
      );
      expect(color.kind, CssCompletionItemKind.color);
      expect(color.sortText, 'z');
      expect(color.documentation?.value, 'red');
    });

    test('an empty `@` after the last parsed node uses variable fallback', () {
      final CssCompletionList list = completeMarked('@color: red; @size: @|');
      expect(labels(list), <String>['@color', '@size']);
    });

    test('a completed LESS variable reference yields no items', () {
      expect(
        labels(completeMarked('@color: red; a { color: @col| }')),
        isEmpty,
      );
    });

    test('LESS variables are scope-aware', () {
      final CssCompletionList local = completeMarked(
        '@global: red; .a { @local: blue; color: @| }',
      );
      expect(
        local.items
            .map((CssCompletionItem i) => i.label)
            .where((String l) => l.startsWith('@') && !l.contains('-')),
        <String>['@local', '@global'],
      );
      final CssCompletionList other = completeMarked(
        '@global: red; .a { @local: blue; } .b { color: @| }',
      );
      expect(
        other.items
            .map((CssCompletionItem i) => i.label)
            .where((String l) => l == '@global' || l == '@local'),
        <String>['@global'],
      );
    });

    test('mixin parameters carry argument-from detail in LESS', () {
      final CssCompletionList list = completeMarked(
        '.m(@color, @size: 2px) { color: @| }',
      );
      final CssCompletionItem param = list.items.firstWhere(
        (CssCompletionItem i) => i.label == '@color',
      );
      expect(param.detail, "argument from '.m'");
      expect(param.documentation, isNull);
      final CssCompletionItem sized = list.items.firstWhere(
        (CssCompletionItem i) => i.label == '@size',
      );
      expect(sized.detail, "argument from '.m'");
      expect(sized.documentation?.value, '2px');
    });

    test('mixin references use makeTermProposal snippets', () {
      final CssCompletionList list = completeMarked(
        '.mixin(@color) { color: @color; }\na { .mixin(|); }',
      );
      expect(labels(list), <String>['.mixin']);
      final CssCompletionItem mixin = list.items.single;
      expect(mixin.kind, CssCompletionItemKind.function);
      expect(mixin.sortText, 'y');
      expect(mixin.detail, '.mixin(@color)');
      expect(mixin.textEdit?.newText, r'.mixin(${1:@color})');
      expect(mixin.insertTextFormat, CssInsertTextFormat.snippet);
    });

    test('a prefixed mixin reference replaces the whole identifier', () {
      final CssCompletionList list = completeMarked(
        '.mixin(@color) { color: @color; }\na { .mix| }',
      );
      expect(labels(list), <String>['.mixin']);
      expect(list.items.single.textEdit?.range, Range(2, 5, 2, 9));
      expect(list.items.single.textEdit?.newText, r'.mixin(${1:@color})');
    });

    test('a completed argument inside a mixin call yields no items', () {
      expect(
        labels(
          completeMarked(
            '.mixin(@color) { color: @color; }\na { .mixin(@color|); }',
          ),
        ),
        isEmpty,
      );
    });

    test('LESS values do not parse `@{...}`; the empty value falls back', () {
      final CssCompletionList list = completeMarked(
        '@c: red; a { color: @{|}; }',
      );
      final List<String> all = labels(list);
      expect(all.take(3), <String>['argb', 'hsl', 'hsla']);
      expect(all.contains('@c'), isTrue);
      expect(
        list.items.firstWhere((CssCompletionItem i) => i.label == '@c')
            .textEdit
            ?.range,
        Range(1, 23, 1, 23),
      );
    });

    test('LESS property-position interpolation proposes selectors + props', () {
      final CssCompletionList list = completeMarked(
        '@name: color; a { @{|}: red; }',
      );
      final List<String> all = labels(list);
      // LESS getCompletionsForDeclarationProperty: selector completions first
      // (pseudo classes), then the property list.
      expect(all.first, ':active');
      expect(all.contains('color'), isTrue);
      expect(list.items.length, greaterThan(cssPropertyEntries.length));
    });
  });

  group('wave131 SCSS @import / module.mixin / identifier interpolation', () {
    CssCompletionList completeMarked(String marked) {
      final int index = marked.indexOf('|');
      final String text =
          marked.substring(0, index) + marked.substring(index + 1);
      final String before = marked.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      return scssService.completion(text, Position(line, column));
    }

    List<String> labels(CssCompletionList list) =>
        list.items.map((CssCompletionItem item) => item.label).toList();

    CssCompletionItem item(CssCompletionList list, String label) =>
        list.items.firstWhere((CssCompletionItem item) => item.label == label);

    test('@import string and url literals yield no items', () {
      // Upstream `isImportPathParent(Import)` dispatches
      // `getCompletionForImportPath` / `getCompletionForUriLiteralValue`,
      // which only call completion participants; Monaco registers none.
      for (final String marked in <String>[
        '@import "|";',
        '@import "fo|";',
        '@import "foo"|;',
        '@import "|',
        "@import '|';",
        '@import url("|");',
        '@import url(|);',
      ]) {
        final CssCompletionList list = completeMarked(marked);
        expect(list.items, isEmpty, reason: marked);
        expect(list.isIncomplete, isFalse, reason: marked);
      }
    });

    test('SCSS @import parses a comma-separated literal list', () {
      expect(completeMarked('@import "a", "|";').items, isEmpty);
      expect(completeMarked('@import "a", url("|");').items, isEmpty);
      // No literal at the cursor: the Import ends at the comma upstream and
      // the stylesheet fallback proposes the top-level list.
      final CssCompletionList afterComma = completeMarked('@import "a", |;');
      expect(afterComma.items, hasLength(396));
      expect(afterComma.items.first.label, '@extend');
    });

    test('@import preamble and missing literal fall back to top-level', () {
      for (final String marked in <String>[
        '@import |;',
        '@import "a" |;',
        '@import "a" scr|;',
        '@import url("a") scr|;',
      ]) {
        final CssCompletionList list = completeMarked(marked);
        expect(list.items, hasLength(396), reason: marked);
        expect(labels(list).take(4), <String>[
          '@extend',
          '@at-root',
          '@debug',
          '@warn',
        ], reason: marked);
      }
    });

    test('@include module.| proposes mixins replacing the module prefix', () {
      final CssCompletionList list = completeMarked(
        '@mixin foo { color: red; } a { @include m.| }',
      );
      expect(labels(list), <String>['foo']);
      final CssCompletionItem mixin = list.items.single;
      expect(mixin.kind, CssCompletionItemKind.function);
      expect(mixin.sortText, 'y');
      expect(mixin.detail, 'foo()');
      expect(mixin.textEdit?.newText, 'foo()');
      // The current word includes the module qualifier: `m.` is replaced.
      expect(mixin.textEdit?.range, Range(1, 41, 1, 43));
      expect(list.itemDefaults.editRange, Range(1, 41, 1, 43));
    });

    test('module-qualified include replaces the prefix and full reference', () {
      final CssCompletionItem prefix = item(
        completeMarked('@mixin foo { color: red; } a { @include m.f| }'),
        'foo',
      );
      expect(prefix.textEdit?.range, Range(1, 41, 1, 44));
      expect(prefix.textEdit?.newText, 'foo()');

      final CssCompletionItem full = item(
        completeMarked('@mixin foo { color: red; } a { @include m.foo| }'),
        'foo',
      );
      expect(full.textEdit?.range, Range(1, 41, 1, 46));
      expect(full.textEdit?.newText, 'foo()');
    });

    test('module-qualified include proposes all in-scope mixins', () {
      final CssCompletionList list = completeMarked(
        '@mixin foo {} @mixin bar {} a { @include m.| }',
      );
      expect(labels(list), <String>['foo', 'bar']);
      expect(
        list.items.map((CssCompletionItem i) => i.textEdit?.range),
        everyElement(Range(1, 42, 1, 44)),
      );

      // `@use ... as m` registers no module symbol: the proposals are still
      // the in-scope mixin declarations, never `math.*` members.
      final CssCompletionList used = completeMarked(
        '@use "sass:math" as m; @mixin foo {} a { @include m.| }',
      );
      expect(labels(used), <String>['foo']);
    });

    test('a failed module accessor dot still proposes in-scope mixins', () {
      final CssCompletionList beforeBrace = completeMarked(
        '@mixin foo {} a { @include m.| }',
      );
      expect(labels(beforeBrace), <String>['foo']);
      expect(beforeBrace.items.single.textEdit?.range, Range(1, 28, 1, 30));

      final CssCompletionList beforeSemicolon = completeMarked(
        '@mixin foo {} a { @include m.|; }',
      );
      expect(labels(beforeSemicolon), <String>['foo']);
      expect(beforeSemicolon.items.single.textEdit?.range, Range(1, 28, 1, 30));
    });

    test('whitespace around the dot disables the module accessor', () {
      expect(
        completeMarked('@mixin foo {} a { @include m. | }').items,
        isEmpty,
      );
      expect(
        completeMarked('@mixin foo {} a { @include m .| }').items,
        isEmpty,
      );
    });

    test('a second dot ends the mixin reference before the cursor', () {
      expect(
        completeMarked('@mixin foo {} a { @include m.n.| }').items,
        isEmpty,
      );
    });

    test('failed module accessor / missing import literal report codes', () {
      final CssParseResult module = scssService.parse(
        '@mixin foo {} a { @include m.; }',
      );
      expect(
        module.parseErrors.map((CssParseError e) => e.code),
        contains('css-identifierexpected'),
      );
      final CssParseResult import = scssService.parse('@import ;');
      expect(
        import.parseErrors.map((CssParseError e) => e.code),
        contains('css-uriorstringexpected'),
      );
      final CssParseResult second = scssService.parse('@import "a", ;');
      expect(
        second.parseErrors.map((CssParseError e) => e.code),
        contains('css-uriorstringexpected'),
      );
    });

    test('module-qualified mixin arguments: empty parens vs inside args', () {
      final CssCompletionList empty = completeMarked(
        '@mixin foo(\$a) { color: red; } a { @include m.foo(|); }',
      );
      expect(labels(empty), <String>['foo']);
      expect(empty.items.single.textEdit?.range, Range(1, 51, 1, 51));
      expect(empty.items.single.textEdit?.newText, r'foo(${1:$a})');
      expect(empty.items.single.detail, r'foo($a)');

      final CssCompletionList inside = completeMarked(
        '@mixin foo(\$a) { color: red; } a { @include m.foo(\$|); }',
      );
      expect(inside.items, isEmpty);
    });

    test('interpolation in a prefixed property proposes only the variable', () {
      final CssCompletionList list = completeMarked(
        r'$p: red; a { foo-#{$p|}: 1px; }',
      );
      expect(labels(list), <String>[r'$p']);
      final CssCompletionItem variable = list.items.single;
      // `$p: red` has a color-string value, so the proposal is `kind: color`.
      expect(variable.kind, CssCompletionItemKind.color);
      expect(variable.documentation?.value, 'red');
      expect(variable.sortText, 'z');
      expect(variable.textEdit?.range, Range(1, 20, 1, 22));
      expect(variable.textEdit?.newText, r'$p');
    });

    test('cursor after a prefixed property interpolation replaces nothing', () {
      final CssCompletionList list = completeMarked(
        r'$p: red; a { foo-#{$p}|: 1px; }',
      );
      expect(labels(list), <String>[r'$p']);
      expect(list.items.single.textEdit?.range, Range(1, 23, 1, 23));
    });

    test('empty interpolation in a prefixed property falls back to props', () {
      final CssCompletionList list = completeMarked(
        r'$p: red; a { foo-#{$|}: 1px; }',
      );
      expect(list.items, hasLength(1011));
      expect(list.items.first.label, '@extend');

      final CssCompletionList multi = completeMarked(
        r'$a: 1; $b: 2; a { foo-#{$a}-#{$|}: 1px; }',
      );
      expect(multi.items, hasLength(1011));
      expect(multi.items.first.label, '@extend');
    });

    test('identifier interpolation in values dispatches the variable', () {
      final CssCompletionList empty = completeMarked(
        r'$x: 10px; a { width: foo-#{$|}; }',
      );
      expect(empty.items, hasLength(97));
      expect(empty.items.first.label, 'auto');
      expect(empty.items.first.textEdit?.range, Range(1, 28, 1, 29));

      final CssCompletionList prefix = completeMarked(
        r'$x: 10px; a { width: foo-#{$x|}; }',
      );
      expect(labels(prefix), <String>[r'$x']);
      expect(prefix.items.single.textEdit?.range, Range(1, 28, 1, 30));

      final CssCompletionList after = completeMarked(
        r'$x: 10px; a { width: foo-#{$x}|; }',
      );
      expect(labels(after), <String>[r'$x']);
      expect(after.items.single.textEdit?.range, Range(1, 31, 1, 31));
    });

    test('identifier interpolation in selectors dispatches the variable', () {
      final CssCompletionList empty = completeMarked(r'$x: 10px; .foo-#{$| }');
      expect(empty.items, hasLength(365));
      expect(empty.items.first.label, 'selector-nest');
      expect(empty.items.first.textEdit?.range, Range(1, 18, 1, 19));

      final CssCompletionList prefix = completeMarked(
        r'$x: 10px; .foo-#{$x| }',
      );
      expect(labels(prefix), <String>[r'$x']);
      expect(prefix.items.single.textEdit?.range, Range(1, 18, 1, 20));
    });
  });

  group('wave131 SCSS %placeholder / @extend semantics', () {
    CssCompletionList completeMarked(String marked) {
      final int index = marked.indexOf('|');
      final String text =
          marked.substring(0, index) + marked.substring(index + 1);
      final String before = marked.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      return scssService.completion(text, Position(line, column));
    }

    List<String> labels(CssCompletionList list) =>
        list.items.map((CssCompletionItem item) => item.label).toList();

    CssCompletionItem item(CssCompletionList list, String label) =>
        list.items.firstWhere((CssCompletionItem item) => item.label == label);

    test('%placeholder rules register Rule symbols for @extend', () {
      final CssCompletionList list = completeMarked(
        '%ph { color: red; } a { @extend | }',
      );
      expect(labels(list), <String>['%ph', 'a']);
      for (final CssCompletionItem rule in list.items) {
        expect(rule.kind, CssCompletionItemKind.function);
        expect(rule.sortText, isNull);
        expect(rule.detail, isNull);
        expect(rule.textEdit?.range, Range(1, 33, 1, 33));
      }
    });

    test('@extend replaces the current selector word, not the statement', () {
      final CssCompletionItem percent = item(
        completeMarked('%ph { color: red; } a { @extend %| }'),
        '%ph',
      );
      expect(percent.textEdit?.range, Range(1, 33, 1, 34));

      final CssCompletionItem complete = item(
        completeMarked('%ph { color: red; } a { @extend %ph| }'),
        '%ph',
      );
      expect(complete.textEdit?.range, Range(1, 33, 1, 36));

      // A plain class prefix uses the same current-word range.
      final CssCompletionItem classPrefix = item(
        completeMarked('.base { color: red; } .x { @extend .b| }'),
        '.base',
      );
      expect(classPrefix.textEdit?.range, Range(1, 36, 1, 38));
      final CssCompletionItem classComplete = item(
        completeMarked('.base { color: red; } .x { @extend .base| }'),
        '.base',
      );
      expect(classComplete.textEdit?.range, Range(1, 36, 1, 41));
    });

    test('placeholder selectors in multi-selector rules are all proposed', () {
      final CssCompletionList list = completeMarked(
        '%ph { color: red; } %two { } a { @extend %ph, | }',
      );
      expect(labels(list), <String>['%ph', '%two', 'a']);

      final CssCompletionList multi = completeMarked(
        '%ph, .x { color: red; } a { @extend | }',
      );
      expect(labels(multi), <String>['%ph', '.x', 'a']);

      final CssCompletionList nested = completeMarked(
        '%ph { color: red; } a { &:hover { @extend | } }',
      );
      expect(labels(nested), <String>['&:hover', '%ph', 'a']);
    });

    test('selector position %placeholder uses the whole-placeholder range', () {
      final CssCompletionList list = completeMarked('%ph| { color: red; }');
      expect(list.items, hasLength(364));
      expect(list.items.first.label, 'selector-nest');
      // Upstream parses `%ph` as one SelectorPlaceholder node, so selector
      // completions replace all of `%ph` (not just the `ph` word).
      expect(list.items.first.textEdit?.range, Range(1, 1, 1, 4));
      final CssCompletionItem pseudo = item(list, ':active');
      expect(pseudo.textEdit?.range, Range(1, 1, 1, 4));
      expect(pseudo.textEdit?.newText, ':active');
      // Placeholders are @extend targets, not offered selector suggestions.
      expect(labels(list), isNot(contains('%ph')));
    });
  });

  group('wave131 SCSS @content upstream-throw cases', () {
    test('the captured reference records the upstream TypeError', () {
      final List<Map<String, dynamic>> throws = referenceScssCompletionThrows();
      expect(throws, hasLength(2));
      for (final Map<String, dynamic> entry in throws) {
        expect(entry['threw'], isTrue, reason: entry['name'] as String);
        expect(
          entry['error'] as String,
          contains('func.getIdentifier is not a function'),
          reason: entry['name'] as String,
        );
      }
    });

    for (final Map<String, dynamic> entry in referenceScssCompletionThrows()) {
      test(
        '${entry['name']}: port throws the same TypeError message',
        () {
          final String text = entry['text'] as String;
          final List<int> position = (entry['position'] as List<dynamic>)
              .cast<int>();
          expect(
            () => scssService.completion(
              text,
              Position(position[0], position[1]),
            ),
            throwsA(
              isA<CssCompletionException>().having(
                (CssCompletionException e) => e.message,
                'message',
                'func.getIdentifier is not a function',
              ),
            ),
          );
        },
      );
    }
  });

  group('wave151 SCSS @content argument crash parity', () {
    // Upstream `doComplete` reaches `getCompletionsForFunctionArgument(arg,
    // func)` for an argument node whose nearest non-Nodelist parent is
    // `MixinContentReference` (no `getIdentifier`): a TypeError. Because
    // `getNodeAtOffset` treats node ends as inclusive, the crash zone is each
    // parsed argument's `[start, end]` range. A nested `Function` (offset past
    // its name) or `Interpolation` (offset past `#`) is handled first and
    // returns normally (`offset > node.offset` short-circuit), as do offsets
    // outside every argument (whitespace between arguments, after `)`).
    CssCompletionList completeMarked(String marked) {
      final int index = marked.indexOf('|');
      final String text =
          marked.substring(0, index) + marked.substring(index + 1);
      final String before = marked.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      return scssService.completion(text, Position(line, column));
    }

    test('throws at complete argument positions', () {
      for (final String marked in <String>[
        '@mixin foo(\$x: 1) { @content(\$|x); }',
        '@mixin foo(\$x: 1) { @content(\$x|); }',
        '@mixin foo { @content(|1); }',
        '@mixin foo { @content(1|); }',
        '@mixin foo { @content(red|); }',
        '@mixin foo { @content(10px|); }',
        '@mixin foo { @content("str|"); }',
        '@mixin foo { @content(1 + |2); }',
        '@mixin foo { @content(\$x: |1); }',
        '@mixin foo { @content(|1, 2); }',
        '@mixin foo { @content(1|, 2); }',
        '@mixin foo { @content(1, |2); }',
        '@mixin foo { @content(1, 2|); }',
        '@mixin foo { @content(\$x| , 2); }',
        '@mixin foo { @content(|rgb(1, 2, 3)); }',
        '@mixin foo { @content(|var(--x)); }',
        '\$v: 1;\n@mixin foo { @content(|#{\$v}); }',
      ]) {
        expect(
          () => completeMarked(marked),
          throwsA(
            isA<CssCompletionException>().having(
              (CssCompletionException e) => e.message,
              'message',
              'func.getIdentifier is not a function',
            ),
          ),
          reason: marked,
        );
      }
      // The same 1-based LSP position as the captured throw fixtures.
      expect(
        () => scssService.completion(
          '@mixin foo { @content(1); }',
          Position(1, 23),
        ),
        throwsA(isA<CssCompletionException>()),
      );
    });

    test('still returns without throwing outside argument nodes', () {
      for (final String marked in <String>[
        // Name / opening paren / empty argument lists / empty slots.
        '@mixin foo { @content(|); }',
        '@mixin foo { @content()|; }',
        '@mixin foo { @content( | ); }',
        '@mixin foo { @content(|, 1); }',
        '@mixin foo { @content(1, |); }',
        '@mixin foo { @content( )|; }',
        '@mixin foo { @content(\$|); }',
        '@mixin foo { @content(#{\$|}); }',
        '@mixin foo { @content(| \$x); }',
        // Whitespace after the comma is not inside either FunctionArgument;
        // after `)` is outside the call entirely.
        '@mixin foo { @content(1,| 2); }',
        '@mixin foo { @content(1, 2)|; }',
        '@mixin foo { @content(red)|; }',
        '@mixin foo { @content(\$x ,| 2); }',
        '@mixin foo { @content(\$x |, 2); }',
        // A nested function/interpolation handles the cursor first once the
        // offset is past its first character.
        '@mixin foo { @content(r|gb(1, 2, 3)); }',
        '@mixin foo { @content(rgb(|1, 2, 3)); }',
        '@mixin foo { @content(rgb(1|, 2, 3)); }',
        '@mixin foo { @content(c|alc(1px + 2px)); }',
        '@mixin foo { @content(v|ar(--x)); }',
        '@mixin foo { @content(var(|--x)); }',
        '\$v: 1;\n@mixin foo { @content(#|{\$v}); }',
        '\$v: 1;\n@mixin foo { @content(#{\$|v}); }',
      ]) {
        final CssCompletionList list = completeMarked(marked);
        expect(list.isIncomplete, isFalse, reason: marked);
      }
      // Non-throwing offsets in the simple cases are empty lists (upstream:
      // `@content(1, |2)` at the space after the comma has no node, `rgb`
      // internals reach the Function handler and produce no items for a
      // non-`var` name, empty args have no FunctionArgument node). Offsets in
      // the `#{...}` / `var(--x)` arguments here still yield an empty list
      // for independent reasons (wave154 closed the general inside-argument
      // deviation: `var(--x)` has no declared custom property to propose, the
      // `#{` opener sits at offset `interpolation.start + 1`, and the other
      // non-`var` calls retain the Function handler's empty result).
      for (final String marked in <String>[
        '@mixin foo { @content(|); }',
        '@mixin foo { @content()|; }',
        '@mixin foo { @content( | ); }',
        '@mixin foo { @content(|, 1); }',
        '@mixin foo { @content(1, |); }',
        '@mixin foo { @content(1,| 2); }',
        '@mixin foo { @content(1, 2)|; }',
        '@mixin foo { @content(red)|; }',
        '@mixin foo { @content(\$x ,| 2); }',
        '@mixin foo { @content(r|gb(1, 2, 3)); }',
        '@mixin foo { @content(rgb(|1, 2, 3)); }',
        '@mixin foo { @content(c|alc(1px + 2px)); }',
        '@mixin foo { @content(v|ar(--x)); }',
        '@mixin foo { @content(var(|--x)); }',
        '\$v: 1;\n@mixin foo { @content(#|{\$v}); }',
      ]) {
        expect(completeMarked(marked).items, isEmpty, reason: marked);
      }
    });
  });

  group('wave131 LESS @import / selector interpolation semantics', () {
    CssCompletionList completeMarked(String marked) {
      final int index = marked.indexOf('|');
      final String text =
          marked.substring(0, index) + marked.substring(index + 1);
      final String before = marked.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      return lessService.completion(text, Position(line, column));
    }

    List<String> labels(CssCompletionList list) =>
        list.items.map((CssCompletionItem item) => item.label).toList();

    test('LESS @import / @import-once literals yield no items', () {
      for (final String marked in <String>[
        '@import "|";',
        '@import "fo|";',
        '@import "foo"|;',
        '@import "|',
        "@import '|';",
        '@import (less) "|";',
        '@import (css) "fo|";',
        '@import-once "|";',
        '@import-once "foo"|;',
        '@import-once url("|");',
        '@import url("|");',
        '@import url(|);',
      ]) {
        final CssCompletionList list = completeMarked(marked);
        expect(list.items, isEmpty, reason: marked);
        expect(list.isIncomplete, isFalse, reason: marked);
      }
    });

    test('LESS import option list and preamble fall back to top-level', () {
      for (final String marked in <String>[
        '@import |;',
        '@import (les|) "a";',
        '@import "a" scr|;',
        '@import "a", "fo|";',
      ]) {
        final CssCompletionList list = completeMarked(marked);
        expect(list.items, hasLength(374), reason: marked);
        expect(labels(list).take(4), <String>[
          '@charset',
          '@counter-style',
          '@font-face',
          '@font-feature-values',
        ], reason: marked);
      }
    });

    test('LESS selector interpolation yields selectors, not variables', () {
      final CssCompletionList full = completeMarked(
        '@x: foo; .prefix-@{x|} { color: red; }',
      );
      expect(labels(full), isNot(contains('@x')));
      expect(full.items, hasLength(357));
      expect(full.items.first.label, ':active');
      // The replace range covers the whole class selector `.prefix-@{x}`.
      expect(full.items.first.textEdit?.range, Range(1, 10, 1, 22));

      final CssCompletionList empty = completeMarked(
        '@x: foo; .prefix-@{|} { color: red; }',
      );
      expect(labels(empty), isNot(contains('@x')));
      expect(empty.items, hasLength(357));
      expect(empty.items.first.textEdit?.range, Range(1, 10, 1, 20));
    });

    test('bare LESS selector interpolation replaces the whole @{...} name', () {
      final CssCompletionList full = completeMarked(
        '@x: foo; @{x|} { color: red; }',
      );
      expect(labels(full), isNot(contains('@x')));
      expect(full.items, hasLength(356));
      expect(full.items.first.label, ':active');
      expect(full.items.first.textEdit?.range, Range(1, 10, 1, 14));

      final CssCompletionList empty = completeMarked(
        '@x: foo; @{|} { color: red; }',
      );
      expect(empty.items, hasLength(356));
      expect(empty.items.first.textEdit?.range, Range(1, 10, 1, 12));
    });

    test('LESS property prefix interpolation completes as properties', () {
      final CssCompletionList full = completeMarked(
        '@p: red; .a { foo-@{p|}: 1px; }',
      );
      expect(labels(full), isNot(contains('@p')));
      expect(full.items, hasLength(992));
      expect(full.items.first.label, ':active');
      expect(full.items.first.textEdit?.range, Range(1, 21, 1, 22));

      final CssCompletionList empty = completeMarked(
        '@p: red; .a { foo-@{|}: 1px; }',
      );
      expect(empty.items, hasLength(992));
      expect(empty.items.first.textEdit?.range, Range(1, 21, 1, 21));
    });
  });

  group('wave133 LESS declaration-value interpolation semantics', () {
    CssCompletionList completeMarked(String marked) {
      final int index = marked.indexOf('|');
      final String text =
          marked.substring(0, index) + marked.substring(index + 1);
      final String before = marked.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      return lessService.completion(text, Position(line, column));
    }

    List<String> labels(CssCompletionList list) =>
        list.items.map((CssCompletionItem item) => item.label).toList();

    test('identifier interpolation in a declaration value completes width values', () {
      final CssCompletionList complete = completeMarked(
        '@x: foo; a { width: foo-@{x|} }',
      );
      // Upstream's value list: keyword/fit-content entries, the global
      // keywords, `var()`, LESS built-in functions and the `@x` variable,
      // not the property/selector list for the interpolation as a property.
      expect(complete.items, hasLength(83));
      expect(complete.items.first.label, 'auto');
      expect(
        labels(complete),
        containsAll(<String>[
          '@x',
          'auto',
          'fit-content',
          'max-content',
          'min-content',
          'initial',
          'inherit',
          'unset',
          'var()',
        ]),
      );
      expect(labels(complete), isNot(contains(':active')));
      expect(labels(complete), isNot(contains('width')));
      // The replace range is the current word inside the interpolation (`x`),
      // not the whole value (`foo-`) nor the interpolation node.
      expect(complete.items.first.textEdit?.range, Range(1, 27, 1, 28));
      expect(complete.itemDefaults.editRange, Range(1, 27, 1, 28));
      expect(complete.items.first.textEdit?.newText, 'auto');

      final CssCompletionList empty = completeMarked(
        '@x: foo; a { width: foo-@{|} }',
      );
      expect(empty.items, hasLength(83));
      expect(labels(empty), contains('@x'));
      expect(labels(empty), isNot(contains(':active')));
      expect(empty.items.first.textEdit?.range, Range(1, 27, 1, 27));
    });

    test('bare interpolation in a declaration value completes width values', () {
      final CssCompletionList complete = completeMarked(
        '@x: foo; a { width: @{x|} }',
      );
      expect(complete.items, hasLength(83));
      expect(complete.items.first.label, 'auto');
      expect(labels(complete), containsAll(<String>['@x', 'auto', 'var()']));
      expect(labels(complete), isNot(contains(':active')));
      expect(complete.items.first.textEdit?.range, Range(1, 23, 1, 24));

      final CssCompletionList empty = completeMarked(
        '@x: foo; a { width: @{|} }',
      );
      expect(empty.items, hasLength(83));
      expect(labels(empty), contains('@x'));
      expect(empty.items.first.textEdit?.range, Range(1, 23, 1, 23));
    });

    test('cursor after the interpolation closing brace falls back to top level', () {
      // Without a `;` before it, the interpolation's `}` closes the
      // declaration block upstream; the offset after `@{x}` is then past the
      // rule set and yields the top-level list.
      final CssCompletionList list = completeMarked(
        '@x: foo; a { width: foo-@{x} |}',
      );
      expect(list.items, hasLength(374));
      expect(list.items.first.label, '@charset');
      expect(labels(list), isNot(contains('auto')));
      expect(list.items.first.textEdit?.range, Range(1, 30, 1, 30));
    });

    test('the trailing interpolation is not a second declaration', () {
      final CssParseResult parsed = lessService.parse(
        '@x: foo; a { width: foo-@{x} }',
      );
      final CssRuleSet rule =
          parsed.stylesheet.children.whereType<CssRuleSet>().last;
      final CssDeclarations declarations = rule.declarations!;
      expect(
        declarations.declarations.map((CssDeclaration d) => d.name).toList(),
        <String>['width'],
      );
      // The value ends at `foo-` (the interpolation is skipped, like
      // upstream); its closing brace closes the block (`{ width: foo-@{x}`).
      expect(declarations.declarations.single.value?.end, 24);
      expect(declarations.end, 28);
      expect(rule.end, 28);
      // Upstream marker order: the Stylesheet's stray-`}` rule error is
      // collected pre-order before the Declarations node's missing-semicolon
      // marker at the interpolation opener (`@` at offset 24).
      expect(
        parsed.parseErrors.map((CssParseError e) => e.code).toList(),
        <String>[
          CssErrorCode.ruleOrSelectorExpected,
          CssErrorCode.semiColonExpected,
        ],
      );
      expect(parsed.parseErrors[0].start, 29);
      expect(parsed.parseErrors[1].start, 24);
      expect(parsed.parseErrors[1].end, 25);
    });

    test('a property interpolation after a semicolon still completes as properties', () {
      // Guard for the resync condition: `foo-@{p}: 1px` after a real `;` is
      // still a property-name interpolation declaration (properties + selector
      // list, 992 items), not value interpolation.
      final CssCompletionList complete = completeMarked(
        '@p: red; .a { color: red; foo-@{p|}: 1px; }',
      );
      expect(complete.items, hasLength(992));
      expect(complete.items.first.label, ':active');
      expect(labels(complete), isNot(contains('@p')));
      expect(complete.items.first.textEdit?.range, Range(1, 33, 1, 34));

      final CssCompletionList empty = completeMarked(
        '@p: red; .a { color: red; foo-@{|}: 1px; }',
      );
      expect(empty.items, hasLength(992));
      expect(empty.items.first.label, ':active');
      expect(empty.items.first.textEdit?.range, Range(1, 33, 1, 33));
    });
  });

  group('wave134 LESS \${...} interpolation and // line comments', () {
    CssCompletionList completeMarked(CssLanguageService service, String marked) {
      final int index = marked.indexOf('|');
      final String text =
          marked.substring(0, index) + marked.substring(index + 1);
      final String before = marked.substring(0, index);
      final int line = '\n'.allMatches(before).length + 1;
      final int column = index - before.lastIndexOf('\n');
      return service.completion(text, Position(line, column));
    }

    List<String> labels(CssCompletionList list) =>
        list.items.map((CssCompletionItem item) => item.label).toList();

    List<String> errorCodes(CssLanguageService service, String text) =>
        service
            .parse(text)
            .parseErrors
            .map((CssParseError error) => error.code)
            .toList();

    test(r'`${...}` in a declaration value completes width values like `@{...}`', () {
      final CssCompletionList identComplete = completeMarked(
        lessService,
        '@x: foo; a { width: foo-\${x|} }',
      );
      expect(identComplete.items, hasLength(83));
      expect(labels(identComplete), containsAll(<String>['@x', 'auto', 'var()']));
      expect(labels(identComplete), isNot(contains(':active')));
      expect(identComplete.items.first.textEdit?.range, Range(1, 27, 1, 28));

      final CssCompletionList identEmpty = completeMarked(
        lessService,
        '@x: foo; a { width: foo-\${|} }',
      );
      expect(identEmpty.items, hasLength(83));
      expect(identEmpty.items.first.textEdit?.range, Range(1, 27, 1, 27));

      final CssCompletionList bareComplete = completeMarked(
        lessService,
        '@x: foo; a { width: \${x|} }',
      );
      expect(bareComplete.items, hasLength(83));
      expect(bareComplete.items.first.label, 'auto');
      expect(bareComplete.items.first.textEdit?.range, Range(1, 23, 1, 24));

      final CssCompletionList bareEmpty = completeMarked(
        lessService,
        '@x: foo; a { width: \${|} }',
      );
      expect(bareEmpty.items, hasLength(83));
      expect(bareEmpty.items.first.textEdit?.range, Range(1, 23, 1, 23));

      // No `;` before the closing brace: the interpolation's `}` closes the
      // block, so a cursor after it yields the top-level list.
      final CssCompletionList after = completeMarked(
        lessService,
        '@x: foo; a { width: foo-\${x} |}',
      );
      expect(after.items, hasLength(374));
      expect(after.items.first.label, '@charset');
      expect(after.items.first.textEdit?.range, Range(1, 30, 1, 30));
    });

    test(r'variable-declaration `${...}` values: selector list for `foo-`, empty list for bare', () {
      final CssCompletionList identComplete = completeMarked(
        lessService,
        '@x: foo; @y: foo-\${x|} ;',
      );
      expect(identComplete.items, hasLength(356));
      expect(identComplete.items.first.label, ':active');
      expect(labels(identComplete), isNot(contains('auto')));
      // The selector-list replace range covers the whole `${x}` selector
      // (`foo-${x}`), while itemDefaults uses the current word `x`.
      expect(identComplete.items.first.textEdit?.range, Range(1, 18, 1, 22));
      expect(identComplete.itemDefaults.editRange, Range(1, 20, 1, 21));

      final CssCompletionList identEmpty = completeMarked(
        lessService,
        '@x: foo; @y: foo-\${|} ;',
      );
      expect(identEmpty.items, hasLength(356));
      expect(identEmpty.items.first.textEdit?.range, Range(1, 18, 1, 20));
      expect(identEmpty.itemDefaults.editRange, Range(1, 20, 1, 20));

      // A bare `${x}` value fails `_parseExpr`; upstream's `finish` passes an
      // empty panic list, so `resync([], [])` consumes the rest of the
      // document to EOF — completion has no node path and yields no items.
      for (final (String marked, List<int> range) in <(String, List<int>)>[
        ('@x: foo; @y: \${x|} ;', <int>[1, 16, 1, 17]),
        ('@x: foo; @y: \${|} ;', <int>[1, 16, 1, 16]),
        ('@x: \${foo|};', <int>[1, 7, 1, 10]),
        ('@x: foo; a { @y: \${x|} ; }', <int>[1, 20, 1, 21]),
        ('@x: foo; a { @y: foo-\${x|} ; }', <int>[1, 24, 1, 25]),
      ]) {
        final CssCompletionList empty = completeMarked(lessService, marked);
        expect(empty.items, isEmpty, reason: marked);
        final Range edit = empty.itemDefaults.editRange;
        expect(
          <int>[
            edit.startLineNumber,
            edit.startColumn,
            edit.endLineNumber,
            edit.endColumn,
          ],
          range,
          reason: marked,
        );
      }

      final CssCompletionList topIdent = completeMarked(
        lessService,
        '@x: foo-\${bar|};',
      );
      expect(topIdent.items, hasLength(356));
      expect(topIdent.items.first.label, ':active');
      expect(topIdent.items.first.textEdit?.range, Range(1, 9, 1, 15));
      expect(topIdent.itemDefaults.editRange, Range(1, 11, 1, 14));
    });

    test(r'parse errors for interpolation recovery match the validation oracle', () {
      expect(
        lessService
            .parse('@x: foo; a { width: foo-\${x} }')
            .parseErrors
            .map((CssParseError e) => <Object>[e.code, e.start])
            .toList(),
        <Object>[
          <Object>[CssErrorCode.ruleOrSelectorExpected, 29],
          <Object>[CssErrorCode.semiColonExpected, 24],
        ],
      );
      expect(
        lessService
            .parse('@x: foo; a { width: \${x} }')
            .parseErrors
            .map((CssParseError e) => <Object>[e.code, e.start])
            .toList(),
        <Object>[
          <Object>[CssErrorCode.ruleOrSelectorExpected, 25],
          <Object>[CssErrorCode.propertyValueExpected, 20],
        ],
      );
      expect(errorCodes(lessService, '@x: \${foo}; a { color: red; }'), <String>[
        CssErrorCode.variableValueExpected,
      ]);
      expect(
        lessService
            .parse('@x: foo-\${bar};')
            .parseErrors
            .map((CssParseError e) => <Object>[e.code, e.start])
            .toList(),
        <Object>[
          <Object>[CssErrorCode.semiColonExpected, 8],
          <Object>[CssErrorCode.leftCurlyExpected, 14],
        ],
      );
      expect(
        lessService
            .parse('a { @y: \${bar}; }')
            .parseErrors
            .map((CssParseError e) => <Object>[e.code, e.start, e.end])
            .toList(),
        <Object>[
          <Object>[CssErrorCode.semiColonExpected, 17, 17],
          <Object>[CssErrorCode.variableValueExpected, 8, 9],
        ],
      );
      expect(
        lessService
            .parse('a { @y: foo-\${bar}; }')
            .parseErrors
            .map((CssParseError e) => <Object>[e.code, e.start])
            .toList(),
        <Object>[
          <Object>[CssErrorCode.ruleOrSelectorExpected, 20],
          <Object>[CssErrorCode.semiColonExpected, 12],
        ],
      );
    });

    test('SCSS / LESS // line comments complete like whitespace', () {
      final CssCompletionList lessBlock = completeMarked(
        lessService,
        'a {\n  // comment\n  col|\n}',
      );
      expect(lessBlock.items, hasLength(991));
      expect(lessBlock.items.first.label, ':active');
      expect(lessBlock.items.first.textEdit?.range, Range(3, 3, 3, 6));

      final CssCompletionList lessValue = completeMarked(
        lessService,
        'a { color: | // c\n}',
      );
      expect(lessValue.items, hasLength(239));
      expect(lessValue.items.first.label, 'argb');
      expect(lessValue.items.first.textEdit?.range, Range(1, 12, 1, 12));

      final CssCompletionList lessTop = completeMarked(
        lessService,
        '// comment\n|',
      );
      expect(lessTop.items, hasLength(374));
      expect(lessTop.items.first.label, '@charset');
      expect(lessTop.items.first.textEdit?.range, Range(2, 1, 2, 1));

      final CssCompletionList scssBlock = completeMarked(
        scssService,
        'a {\n  // comment\n  col|\n}',
      );
      expect(scssBlock.items, hasLength(1011));
      expect(scssBlock.items.first.label, '@extend');
      // SCSS at-directive items carry no textEdit upstream; itemDefaults
      // still replaces the typed word `col`.
      expect(scssBlock.items.first.textEdit, isNull);
      expect(scssBlock.itemDefaults.editRange, Range(3, 3, 3, 6));

      final CssCompletionList scssValue = completeMarked(
        scssService,
        'a { color: | // c\n}',
      );
      expect(scssValue.items, hasLength(242));
      expect(scssValue.items.first.label, 'red');
      expect(scssValue.items.first.textEdit?.range, Range(1, 12, 1, 12));

      final CssCompletionList scssInside = completeMarked(
        scssService,
        'a { color: red; // |\n}',
      );
      expect(scssInside.items, hasLength(1011));
      expect(scssInside.items.first.label, '@extend');
      expect(scssInside.items.first.textEdit, isNull);
      expect(scssInside.itemDefaults.editRange, Range(1, 20, 1, 20));
    });
  });
}

void _addParityTest(CssLanguageService service, Map<String, dynamic> entry) {
  test(entry['name'] as String, () {
    final String text = entry['text'] as String;
    final List<int> position = (entry['position'] as List<dynamic>).cast<int>();
    final CssParseResult parsed = service.parse(text);
    final CssCompletionList list = service.completion(
      text,
      Position(position[0], position[1]),
      parsed: parsed,
    );
    final Map<String, dynamic> actual = completionListToJson(list);
    expect(actual['isIncomplete'], entry['isIncomplete']);
    expectJsonEquals(
      actual['itemDefaults'],
      entry['itemDefaults'],
      reason: '${entry['name']} itemDefaults',
    );
    final List<Map<String, dynamic>> actualItems =
        (actual['items'] as List<dynamic>).cast<Map<String, dynamic>>();
    final List<Map<String, dynamic>> expectedItems =
        (entry['items'] as List<dynamic>).cast<Map<String, dynamic>>();
    expect(
      actualItems.length,
      expectedItems.length,
      reason: '${entry['name']} item count',
    );
    for (int i = 0; i < expectedItems.length; i++) {
      final Map<String, dynamic> expected = expectedItems[i];
      final Map<String, dynamic> received = actualItems[i];
      for (final String key in expected.keys) {
        expectJsonEquals(
          received[key],
          expected[key],
          reason: '${entry['name']} item $i ($key, '
              'label=${expected['label']})',
        );
      }
    }
  });
}


bool _documentationMatches(
  CssCompletionDocumentation? documentation,
  Object? expected,
) {
  final Object? actual = completionDocumentationToJson(documentation);
  try {
    expectJsonEquals(actual, expected);
    return true;
  } on StateError {
    return false;
  }
}
