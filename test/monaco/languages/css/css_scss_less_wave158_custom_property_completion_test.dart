// Wave158 SCSS custom-property declaration value completion tests.
//
// Upstream (`vscode-css-languageservice@6.2.14`): `--name: value` is parsed as
// `CustomPropertyDeclaration` (extends `Declaration` but has its own
// `NodeType`). `getCompletionsForExpression` calls
// `expression.findParent(nodes.NodeType.Declaration)`, which matches the exact
// node type, so a custom property's own `Expression` never matches:
//
//   * `;`/EOF-terminated expression (`.x { --a: |red; }`, `.x { --a: |red`):
//     `getTermProposals(undefined, null)` only -> the 42 SCSS built-in
//     functions; no `--a` variable, no `collectValues` values, no property
//     list. This holds at every offset inside the expression, including
//     `#fff`, `10px`, `1 + 2` and function-call values (the expression's own
//     children still short-circuit as upstream: e.g. `rgb(|1, 2, 3)` is
//     empty, only the expression start falls back).
//   * no semicolon before the block `}` (`.x { --a: |red }`):
//     `_tryParseCustomPropertyDeclaration` falls back to
//     `_parseCustomPropertyValue`, a plain `Node` child (not `value`). The
//     node path walks straight to `Declarations` ->
//     `getCompletionsForDeclarationValue`: `--a` is proposed as `var(--a)`
//     with `kind: Variable`, no documentation (symbol value is `''`, not the
//     raw value text, so it is not a color), the current-word replace range,
//     other same-name declarations' identifiers collected from their
//     `Expression` values, and the 42 built-ins.
//   * custom property inside an SCSS nested property
//     (`.x { font: { --a: |red; } }`): the walk past the custom property finds
//     the enclosing `font` `Declaration`, so the font declaration-value list
//     (78 items: 34 font enum values, 43 functions, `--a` color) is proposed.
//
// All expectations were captured from upstream by
// `tools/capture_upstream.mjs` into the 7
// `scss_custom_property_declaration_value*` cases of
// `reference/upstream_css_reference.json` (`scssCompletion`), which the
// parity loop in `css_completion_scss_less_upstream_test.dart` replays. The
// tests below pin the same values at offsets the capture does not list and
// the CSS-language behavior of the shared completion engine
// (`.x { --a: red; }` at the expression start still proposes `--a` in CSS
// because `getTermProposals` returns nothing and the walk continues; inside
// the expression it returns 0 items).
//
// Adjacent pre-existing parser-shape quirk NOT fixed here (documented
// residual): the empty custom property `.x { --a: ; }` — the port declaration
// ends at `:` with no recorded semicolon (upstream `CustomPropertyDeclaration`
// 5..9 with `semicolonPosition` 10 and an empty plain-Node child), so
// completion at offsets 8, 11, 12 and 13 differs from upstream (port: property
// list missing `$0;` at `:`, 43/43/43 value items after the `;`; upstream:
// property list, 0, 1012/1012 top-level items).

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

CssLanguageService _service(String language) =>
    CssLanguageService(languageId: language);

CssCompletionList _complete(
  CssLanguageService service,
  String text,
  int offset,
) {
  final CssParseResult parsed = service.parse(text);
  return service.completion(
    text,
    parsed.document.positionAt(offset),
    parsed: parsed,
  );
}

CssCompletionItem _item(CssCompletionList list, String label) {
  return list.items.firstWhere(
    (CssCompletionItem item) => item.label == label,
    orElse: () => throw StateError('missing completion item $label'),
  );
}

List<int> _range(CssTextEdit? edit) {
  final Range range = edit!.range;
  return <int>[
    range.startLineNumber,
    range.startColumn,
    range.endLineNumber,
    range.endColumn,
  ];
}

void main() {
  group('wave158 SCSS custom-property declaration value completion', () {
    test('semicolon-terminated value proposes only the 42 built-in '
        'functions at every value offset', () {
      const String text = '.x { --a: red; }\n';
      final CssLanguageService service = _service('scss');
      // Offsets 10..13: inside `red` and at its terminating `;`.
      for (final int offset in <int>[10, 11, 12, 13]) {
        final CssCompletionList list = _complete(service, text, offset);
        expect(list.items, hasLength(42), reason: 'offset $offset');
        expect(
          list.items.every(
            (CssCompletionItem i) => i.kind == CssCompletionItemKind.function,
          ),
          isTrue,
          reason: 'offset $offset',
        );
        expect(list.items.first.label, 'unquote', reason: 'offset $offset');
        expect(list.items.last.label, 'call', reason: 'offset $offset');
        expect(
          list.items.where((CssCompletionItem i) => i.label == '--a'),
          isEmpty,
          reason: 'no custom-property variable proposal at offset $offset',
        );
        // current word: '' at 10 (col 11), 'r'/'re'/'red' at 11..13.
        expect(
          list.itemDefaults.editRange,
          Range(1, 11, 1, offset + 1),
          reason: 'itemDefaults at offset $offset',
        );
        final CssCompletionItem first = list.items.first;
        expect(first.sortText, 'z');
        expect(first.detail, r'unquote($string)');
        expect(first.insertTextFormat, CssInsertTextFormat.snippet);
        expect(_range(first.textEdit), <int>[1, 11, 1, offset + 1]);
      }
      // At the space just after the colon (offset 9, before the expression
      // starts) the walk reaches the declaration-value completion: `--a` is a
      // color (value `red`), followed by the 42 functions.
      final CssCompletionList beforeValue = _complete(service, text, 9);
      expect(beforeValue.items, hasLength(43));
      final CssCompletionItem custom = _item(beforeValue, '--a');
      expect(custom.kind, CssCompletionItemKind.color);
      expect(custom.textEdit?.newText, 'var(--a)');
      expect(_range(custom.textEdit), <int>[1, 10, 1, 10]);
    });

    test('hex, numeric, arithmetic, function and priority values take the '
        'same expression path', () {
      final CssLanguageService service = _service('scss');
      const List<(String, int)> samples = <(String, int)>[
        ('.x { --a: #fff; }\n', 11),
        ('.x { --a: 10px; }\n', 11),
        ('.x { --a: 1 + 2; }\n', 12),
        ('.x { --a: rgb(1, 2, 3); }\n', 10),
        ('.x { --a: red !important; }\n', 12),
        ('.x { --a: url(x.png); }\n', 10),
      ];
      for (final (String text, int offset) in samples) {
        final CssCompletionList list = _complete(service, text, offset);
        expect(list.items, hasLength(42), reason: text);
        expect(
          list.items.any((CssCompletionItem i) => i.label == '--a'),
          isFalse,
          reason: 'no --a at $text @$offset',
        );
        expect(
          list.items.every(
            (CssCompletionItem i) => i.kind == CssCompletionItemKind.function,
          ),
          isTrue,
          reason: text,
        );
      }
      // A function value's interior still short-circuits upstream
      // (`getCompletionsForExpression` sees a Function child, not
      // NumericValue/Identifier): `rgb(|1, 2, 3)` proposes nothing.
      expect(
        _complete(service, '.x { --a: rgb(1, 2, 3); }\n', 11).items,
        isEmpty,
      );
    });

    test('no-semicolon fallback proposes `--a` as a Variable with empty '
        'documentation and current-word ranges', () {
      const String text = '.x { --a: red }\n';
      final CssLanguageService service = _service('scss');
      // Every offset from the value start through the closing `}`/newline
      // takes the plain-Node fallback path.
      const List<(int, List<int>)> samples = <(int, List<int>)>[
        (10, <int>[1, 11, 1, 11]),
        (11, <int>[1, 11, 1, 12]),
        (12, <int>[1, 11, 1, 13]),
        (13, <int>[1, 11, 1, 14]),
        (14, <int>[1, 15, 1, 15]),
        (15, <int>[1, 16, 1, 16]),
      ];
      for (final (int offset, List<int> range) in samples) {
        final CssCompletionList list = _complete(service, text, offset);
        expect(list.items, hasLength(43), reason: 'offset $offset');
        final CssCompletionItem custom = _item(list, '--a');
        expect(
          custom.kind,
          CssCompletionItemKind.variable,
          reason: 'offset $offset (empty symbol value, not a color)',
        );
        expect(custom.documentation, isNotNull);
        expect(custom.documentation!.isMarkdown, isFalse);
        expect(
          custom.documentation!.value,
          '',
          reason: 'fallback symbol value is the empty string',
        );
        expect(custom.textEdit?.newText, 'var(--a)');
        expect(custom.sortText, 'z');
        expect(_range(custom.textEdit), range, reason: 'range at $offset');
        expect(
          list.items.where(
            (CssCompletionItem i) => i.kind == CssCompletionItemKind.function,
          ),
          hasLength(42),
        );
      }
    });

    test('fallback collects other same-name declaration identifiers but '
        'not its own or fallback values', () {
      const String text = '.x { --a: red }\n.y { --a: blue; }';
      final CssLanguageService service = _service('scss');
      final CssCompletionList atRed = _complete(service, text, 10);
      expect(atRed.items, hasLength(44));
      // Upstream `collectValues` collects `blue` from the other `Expression`
      // value first, then `getVariableProposals` (`--a`, Variable) and the
      // 42 built-ins.
      expect(atRed.items[0].label, 'blue');
      expect(atRed.items[0].kind, CssCompletionItemKind.value);
      expect(atRed.items[0].textEdit?.newText, 'blue');
      expect(_range(atRed.items[0].textEdit), <int>[1, 11, 1, 11]);
      expect(_item(atRed, '--a').kind, CssCompletionItemKind.variable);
      expect(
        atRed.items.where((CssCompletionItem i) => i.label == 'red'),
        isEmpty,
        reason: 'the fallback declaration has no value to collect',
      );
      // In the semicolon-terminated `.y` declaration the expression path wins:
      // no `blue` value item, no `--a` variable, only the 42 built-ins.
      final int blueOffset = text.indexOf('blue');
      final CssCompletionList atBlue = _complete(service, text, blueOffset);
      expect(atBlue.items, hasLength(42));
      expect(
        atBlue.items.any((CssCompletionItem i) => i.label == '--a'),
        isFalse,
      );
      expect(
        atBlue.items.any((CssCompletionItem i) => i.label == 'blue'),
        isFalse,
      );
    });

    test('nested property custom property expression walks to the enclosing '
        'font declaration', () {
      const String text = '.x { font: { --a: red; } }\n';
      final CssLanguageService service = _service('scss');
      final int redOffset = text.indexOf('red');
      for (final int offset in <int>[redOffset, redOffset + 1, redOffset + 2]) {
        final CssCompletionList list = _complete(service, text, offset);
        expect(list.items, hasLength(78), reason: 'offset $offset');
        expect(list.items.first.label, '100');
        expect(list.items.first.kind, CssCompletionItemKind.value);
        expect(
          list.items.where(
            (CssCompletionItem i) => i.kind == CssCompletionItemKind.function,
          ),
          hasLength(43),
        );
        expect(_item(list, '--a').kind, CssCompletionItemKind.color);
        expect(_item(list, 'bold').kind, CssCompletionItemKind.value);
        expect(_item(list, 'unquote').kind, CssCompletionItemKind.function);
      }
    });

    test('CSS shares the expression/fallback rules (no built-in functions '
        'to stop the walk)', () {
      final CssLanguageService service = _service('css');
      const String semi = '.x { --a: red; }\n';
      // Inside the expression CSS `getTermProposals` returns nothing; an
      // offset past the expression start returns the empty list.
      expect(_complete(service, semi, 11).items, isEmpty);
      expect(_complete(service, semi, 12).items, isEmpty);
      // At the expression start the walk continues to the declaration value
      // completion: `--a` is a color because the symbol value is `red`.
      final CssCompletionList atStart = _complete(service, semi, 10);
      expect(atStart.items, hasLength(1));
      expect(atStart.items.single.label, '--a');
      expect(atStart.items.single.kind, CssCompletionItemKind.color);
      // Without a semicolon the fallback path sets the symbol value to ''
      // (Variable, empty documentation) and uses the current-word range.
      const String fallbackText = '.x { --a: red }\n';
      final CssCompletionList fallback = _complete(service, fallbackText, 10);
      expect(fallback.items, hasLength(1));
      expect(fallback.items.single.label, '--a');
      expect(fallback.items.single.kind, CssCompletionItemKind.variable);
      expect(fallback.items.single.documentation?.value, '');
      expect(_range(fallback.items.single.textEdit), <int>[1, 11, 1, 11]);
    });
  });
}
