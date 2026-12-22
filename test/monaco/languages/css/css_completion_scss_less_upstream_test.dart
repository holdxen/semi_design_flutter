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
