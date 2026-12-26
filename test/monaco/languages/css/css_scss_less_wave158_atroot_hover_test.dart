// Wave158 SCSS invalid `@at-root` header hover tests.
//
// Upstream (`vscode-css-languageservice@6.2.14`, `services/cssHover.js`)
// walks `getNodePath` top-down and stops on the recovered `Selector` node
// that the SCSS parser attaches to the `@at-root` RuleSet:
//
//   * `@at-root (without: media, supports) { .a { color: red; } }` — the
//     failed query (`css-rparentexpected` at the comma, resync `[CurlyR]`)
//     leaves one `Selector` spanning the placeholder through the first `}`:
//     0..56. `toElement` falls through `SelectorPlaceholder` (the text does
//     not match `@at-root`) to the `ElementNameSelector` case and `unescape`
//     stops at the first space, so the selector prints `<@at-root>` with
//     specificity `(0, 0, 0)` and range 0..56. The swallowed `.a` markup is
//     never printed and the accepted RuleSet end (58) is not the range.
//     Offsets 57..59 (the space, closing brace and trailing newline/EOF) are
//     outside the recovered Selector and hover as `null`.
//   * `@at-root (with: rule) and (without: media) { .a { color: red; } }` —
//     the query parses, `and` is a trailing simple selector and the body
//     resync `[CurlyR, SemiColon]` ends the RuleSet at the `.a` body's `;`
//     (61). The selector (`<@at-root> … <and>`, `(0, 0, 1)`) spans only
//     0..25; offsets 26..66 hover as `null`.
//
// The same placeholder grammar drives the malformed query shapes; their
// recovered selector is the at-rule start through the last parsed selector
// part, with `null` after it. Every expectation here is also pinned by the
// 835-case hover oracle (`wave158_at_root_*` fixtures in
// `reference/upstream_scss_less_hover_reference.json`, captured by
// `tools/capture_scss_less_hover.mjs`); this file adds the full-position
// sweeps plus a regression guard for AST parent pointers.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/languages/css/css.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';

CssLanguageService _service() => CssLanguageService(languageId: 'scss');

const String _specZero =
    '[Selector Specificity](https://developer.mozilla.org/docs/Web/CSS/'
    'Specificity): (0, 0, 0)';
const String _specOne =
    '[Selector Specificity](https://developer.mozilla.org/docs/Web/CSS/'
    'Specificity): (0, 0, 1)';
const String _specClass =
    '[Selector Specificity](https://developer.mozilla.org/docs/Web/CSS/'
    'Specificity): (0, 1, 0)';

class _Sweep {
  const _Sweep(
    this.name,
    this.text,
    this.html,
    this.specificity,
    this.endOffset,
  );

  final String name;
  final String text;
  final String html;
  final String specificity;

  /// Last offset of the recovered `Selector` (inclusive); hover applies to
  /// every offset `0..endOffset` and is `null` after it.
  final int endOffset;
}

/// Upstream cursor positions: the recovered `Selector` range is
/// `startOffset..endOffset` in 0-based offsets, i.e. 1-based `1:1..1:end+1`.
void _expectSweep(_Sweep sweep) {
  final CssLanguageService service = _service();
  final CssParseResult parsed = service.parse(sweep.text);
  for (int offset = 0; offset <= sweep.text.length; offset++) {
    final CssHover? hover = service.hover(
      sweep.text,
      parsed.document.positionAt(offset),
      parsed: parsed,
    );
    if (offset <= sweep.endOffset) {
      expect(hover, isNotNull, reason: '${sweep.name} offset $offset');
      expect(
        hover!.kind,
        CssHoverContentsKind.markedStrings,
        reason: '${sweep.name} offset $offset',
      );
      expect(
        hover.markedStrings,
        hasLength(2),
        reason: '${sweep.name} $offset',
      );
      expect(hover.markedStrings[0].language, 'html');
      expect(
        hover.markedStrings[0].value,
        sweep.html,
        reason: '${sweep.name} html at $offset',
      );
      expect(hover.markedStrings[1].language, isNull);
      expect(
        hover.markedStrings[1].value,
        sweep.specificity,
        reason: '${sweep.name} specificity at $offset',
      );
      expect(
        <int>[
          hover.range!.startLineNumber,
          hover.range!.startColumn,
          hover.range!.endLineNumber,
          hover.range!.endColumn,
        ],
        <int>[1, 1, 1, sweep.endOffset + 1],
        reason: '${sweep.name} range at $offset',
      );
    } else {
      expect(hover, isNull, reason: '${sweep.name} null at $offset');
    }
  }
}

void main() {
  final List<_Sweep> sweeps = <_Sweep>[
    const _Sweep(
      'invalid multi-condition comma query',
      '@at-root (without: media, supports) { .a { color: red; } }\n',
      '<@at-root>',
      _specZero,
      56,
    ),
    const _Sweep(
      'invalid multi-condition and query',
      '@at-root (with: rule) and (without: media) { .a { color: red; } }\n',
      '<@at-root>\n  …\n    <and>',
      _specOne,
      25,
    ),
    const _Sweep(
      'query missing with/without keyword (`media: all`)',
      '@at-root (media: all) { .a { color: red; } }\n',
      '<@at-root>\n  …\n    <media>',
      _specOne,
      15,
    ),
    const _Sweep(
      'query missing colon (`without media`)',
      '@at-root (without media) { .a { color: red; } }\n',
      '<@at-root>\n  …\n    <media>',
      _specOne,
      23,
    ),
    const _Sweep(
      'query missing identifier (`without:`)',
      '@at-root (without:) { .a { color: red; } }\n',
      '<@at-root>',
      _specZero,
      18,
    ),
    const _Sweep(
      'query unbalanced paren (`without: media { ...`)',
      '@at-root (without: media { .a { color: red; } }\n',
      '<@at-root>',
      _specZero,
      45,
    ),
    const _Sweep(
      'query extra closing paren (`(with: rule))`)',
      '@at-root (with: rule)) { .a { color: red; } }\n',
      '<@at-root>',
      _specZero,
      21,
    ),
    const _Sweep(
      'query missing opening paren (`without: media`)',
      '@at-root without: media { .a { color: red; } }\n',
      '<element>\n  …\n    <without>',
      _specOne,
      16,
    ),
    const _Sweep(
      'query colon only (`(: media)`)',
      '@at-root (: media) { .a { color: red; } }\n',
      '<@at-root>',
      _specZero,
      10,
    ),
    const _Sweep(
      'query empty parens (`()`)',
      '@at-root () { .a { color: red; } }\n',
      '<@at-root>',
      _specZero,
      10,
    ),
  ];

  group('wave158 invalid @at-root header hover (all positions)', () {
    for (final _Sweep sweep in sweeps) {
      test(sweep.name, () => _expectSweep(sweep));
    }
  });

  group('wave158 invalid @at-root hover semantics', () {
    test('comma form is not the swallowed trailing `.a` markup', () {
      const String text =
          '@at-root (without: media, supports) { .a { color: red; } }\n';
      final CssHover? hover = _service().hover(text, const Position(1, 20));
      expect(hover, isNotNull);
      expect(hover!.markedStrings.first.value, '<@at-root>');
      expect(hover.markedStrings.first.value, isNot(contains('class="a"')));
      expect(
        hover.markedStrings.last.value,
        contains('(0, 0, 0)'),
        reason: 'the swallowed `.a` class must not score',
      );
      // Upstream Selector 0..56 -> 1-based columns 1..57, not the at-rule
      // end (column 59).
      expect(hover.range!.startColumn, 1);
      expect(hover.range!.endColumn, 57);
    });

    test('and form range is the recovered selector 0..25, not the RuleSet end '
        '(61)', () {
      const String text =
          '@at-root (with: rule) and (without: media) { .a { color: red; } }\n';
      final CssHover? hover = _service().hover(text, const Position(1, 23));
      expect(hover, isNotNull);
      expect(hover!.markedStrings.first.value, '<@at-root>\n  …\n    <and>');
      expect(hover.markedStrings.last.value, contains('(0, 0, 1)'));
      expect(hover.range!.endColumn, 26);
      expect(_service().hover(text, const Position(1, 27)), isNull);
      expect(_service().hover(text, const Position(1, 62)), isNull);
    });

    test('trailing comma after a query keeps the recovered selectors and '
        'reparses `color: red;` as a RuleSet', () {
      const String text = '@at-root (with: rule) .b, { color: red; }\n';
      final CssLanguageService service = _service();
      final CssParseResult parsed = service.parse(text);
      // 0..24: `<@at-root> … <element class="b">` / (0, 1, 0).
      for (int offset = 0; offset <= 24; offset++) {
        final CssHover? hover = service.hover(
          text,
          parsed.document.positionAt(offset),
        );
        expect(hover, isNotNull, reason: 'offset $offset');
        expect(
          hover!.markedStrings.first.value,
          '<@at-root>\n  …\n    <element class="b">',
        );
        expect(hover.markedStrings.last.value, _specClass);
        expect(
          <int>[hover.range!.startColumn, hover.range!.endColumn],
          <int>[1, 25],
        );
      }
      // 25..27 (comma end, space, `{`): no selector.
      for (int offset = 25; offset <= 27; offset++) {
        expect(
          service.hover(text, parsed.document.positionAt(offset)),
          isNull,
          reason: 'offset $offset',
        );
      }
      // 28..33: upstream reparses `color` as a top-level RuleSet selector
      // (`<color>`, (0, 0, 1), range 1:29..1:34).
      for (int offset = 28; offset <= 33; offset++) {
        final CssHover? hover = service.hover(
          text,
          parsed.document.positionAt(offset),
        );
        expect(hover, isNotNull, reason: 'offset $offset');
        expect(hover!.markedStrings.first.value, '<color>');
        expect(hover.markedStrings.last.value, _specOne);
        expect(
          <int>[hover.range!.startColumn, hover.range!.endColumn],
          <int>[29, 34],
        );
      }
      for (int offset = 34; offset <= text.length; offset++) {
        expect(
          service.hover(text, parsed.document.positionAt(offset)),
          isNull,
          reason: 'offset $offset',
        );
      }
      expect(service.hover(text, const Position(2, 1)), isNull);
    });

    test('at-root body offsets after the recovered selector hover null', () {
      const String comma =
          '@at-root (without: media, supports) { .a { color: red; } }\n';
      const String andForm =
          '@at-root (with: rule) and (without: media) { .a { color: red; } }\n';
      // Comma: the recovered Selector spans 0..56 (through the first `}` of
      // the swallowed body), so every offset up to and including the `}` at
      // column 57 hovers; only the space at column 58, the final `}` at
      // column 59 and EOF do not.
      expect(
        _service().hover(comma, const Position(1, 57)),
        isNotNull,
        reason: 'offset 56 is the last offset inside the swallowed selector',
      );
      for (final Position position in <Position>[
        const Position(1, 58),
        const Position(1, 59),
        const Position(2, 1),
      ]) {
        expect(
          _service().hover(comma, position),
          isNull,
          reason: 'comma $position',
        );
      }
      for (final Position position in <Position>[
        const Position(1, 27),
        const Position(1, 28),
        const Position(1, 47),
        const Position(1, 63),
        const Position(1, 64),
        const Position(1, 66),
        const Position(2, 1),
      ]) {
        expect(
          _service().hover(andForm, position),
          isNull,
          reason: 'and $position',
        );
      }
    });

    test('repeated full sweeps do not re-parent the recovered selector nodes', () {
      const String text =
          '@at-root (with: rule) and (without: media) { .a { color: red; } }\n';
      final CssLanguageService service = _service();
      final CssParseResult parsed = service.parse(text);
      final CssAtRule atRule = parsed.stylesheet.children
          .whereType<CssAtRule>()
          .single;
      final CssNode wrapper = atRule.children.first.children.first;
      final CssNode trailing = wrapper.children.last;
      expect(trailing.type, CssNodeType.tagSelector);
      expect(trailing.parent, same(wrapper));
      final List<String> firstSweep = <String>[];
      for (int offset = 0; offset <= text.length; offset++) {
        final CssHover? hover = service.hover(
          text,
          parsed.document.positionAt(offset),
          parsed: parsed,
        );
        firstSweep.add(_hoverKey(hover));
      }
      // The scoring selector used to call `addChild` on the live wrapper
      // parts, re-parenting the `and` tag into a throwaway selector; the
      // next sweep then found a CssSelector on the node path and printed
      // `<element>` instead of `<@at-root>`.
      expect(trailing.parent, same(wrapper));
      for (int offset = 0; offset <= text.length; offset++) {
        final CssHover? hover = service.hover(
          text,
          parsed.document.positionAt(offset),
          parsed: parsed,
        );
        expect(_hoverKey(hover), firstSweep[offset], reason: 'offset $offset');
      }
      final CssHover? andHover = service.hover(text, const Position(1, 23));
      expect(andHover!.markedStrings.first.value, '<@at-root>\n  …\n    <and>');
    });

    test('explicit parsed hover equals implicit parse at sampled offsets', () {
      const String text =
          '@at-root (without: media, supports) { .a { color: red; } }\n';
      final CssLanguageService service = _service();
      final CssParseResult parsed = service.parse(text);
      for (int offset in <int>[0, 8, 15, 25, 35, 56, 57, 58, 59]) {
        final CssHover? implicit = service.hover(
          text,
          parsed.document.positionAt(offset),
        );
        final CssHover? explicit = service.hover(
          text,
          parsed.document.positionAt(offset),
          parsed: parsed,
        );
        expect(
          _hoverKey(explicit),
          _hoverKey(implicit),
          reason: 'offset $offset',
        );
      }
    });
  });
}

String _hoverKey(CssHover? hover) {
  if (hover == null) return 'null';
  return '${hover.markedStrings.map((CssHoverMarkedString m) => '${m.language ?? ''}:${m.value}').join('|')}'
      '@${hover.range?.startLineNumber}:${hover.range?.startColumn}-'
      '${hover.range?.endLineNumber}:${hover.range?.endColumn}';
}
