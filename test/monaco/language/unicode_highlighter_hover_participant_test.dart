// `UnicodeHighlighterHoverParticipant` — the synchronous hover participant of
// `contrib/unicodeHighlighter` (MON-F-60 UI, hover wiring).
//
// Upstream reference (VS Code @ bfbf12b35b9):
//   * `src/vs/editor/contrib/unicodeHighlighter/browser/unicodeHighlighter.ts`
//     — `export class UnicodeHighlighterHoverParticipant` with
//       `hoverOrdinal = 5`, `computeSync(anchor, lineDecorations)` returning one
//       `MarkdownHover` per distinct reason (`ordinal` starts at 300) whose
//       markdown is `reason + ' ' + [Adjust settings](command:…)`, and
//       `UnicodeHighlighterHover.isValidForHoverAnchor` = `HoverAnchorType.Range`
//       && `range.startColumn <= anchor.startColumn &&
//          range.endColumn >= anchor.endColumn`;
//   * `src/vs/editor/contrib/hover/browser/hoverTypes.ts` — the other
//     participants' ordinals (marker 1, markdown 3, inlay hints 6), which
//     `ContentHoverWidgetWrapper` sorts by;
//   * `src/vs/editor/contrib/hover/browser/contentHoverComputer.ts` —
//     `computeSync` concatenates *every* participant's parts (no provider is
//     required) and `coalesce()` drops parts whose
//     `isValidForHoverAnchor(anchor)` is false.
//
// Expectations come from that source, not from the port's implementation.

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter_commands.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _invisible = '\u200B'; // ZERO WIDTH SPACE
const String _enDash = '\u2013'; // ambiguous with the ASCII hyphen

/// A trusted workspace with the upstream defaults: invisible + ambiguous
/// characters are highlighted, non-basic ASCII is not (that toggle is
/// `inUntrustedWorkspace` and the workspace is trusted), so a character's
/// reason is its specific one instead of `nonBasicAscii`.
UnicodeHighlighter _service() =>
    UnicodeHighlighter(options: const UnicodeHighlightOptions());

/// Highlights of one line, in document order (what the view stores from the
/// scan and what `getLineDecorations` would return for the anchor's line).
List<UnicodeHighlight> _line(String text) {
  final UnicodeHighlighter service = _service();
  return service.highlightTarget(_InMemoryTarget(text)).highlights;
}

class _InMemoryTarget implements UnicodeCharacterSearcherTarget {
  _InMemoryTarget(this.text);

  final String text;

  @override
  int getLineCount() => 1;

  @override
  String getLineContent(int lineNumber) => text;
}

Range _anchor(int column) => Range(1, column, 1, column);

void main() {
  test('hoverOrdinal matches upstream (marker 1, markdown 3, unicode 5, '
      'inlay hints 6)', () {
    expect(UnicodeHighlighterHoverParticipant.hoverOrdinal, 5);
    // The participants this port already models keep their upstream ordinals:
    // the provider/markdown rows are 3 and the inlay-hint rows are 6, so the
    // unicode rows sit between them in the rendered hover.
    expect(UnicodeHighlighterHoverParticipant.hoverOrdinal, greaterThan(3));
    expect(UnicodeHighlighterHoverParticipant.hoverOrdinal, lessThan(6));
    expect(UnicodeHighlighterHoverParticipant.firstOrdinal, 300);
  });

  test('a hover anchor on an invisible character yields the upstream row', () {
    final List<UnicodeHighlight> decorations = _line('a${_invisible}b');
    expect(decorations, hasLength(1));

    final List<UnicodeHighlightHoverEntry> rows =
        UnicodeHighlighterHoverParticipant.computeSync(
          anchor: _anchor(2),
          lineDecorations: decorations,
        );
    expect(rows, hasLength(1));
    final UnicodeHighlightHoverEntry row = rows.single;
    expect(row.text, 'The character `U+200b` is invisible.');
    expect(row.ordinal, 300);
    expect(row.range, Range(1, 2, 1, 3));
    // `createCommandUri(ShowExcludeOptions.ID, adjustSettingsArgs)`
    expect(row.adjustSettingsUri, startsWith('command:'));
    expect(
      row.adjustSettingsUri,
      'command:${MonacoUnicodeHighlightCommands.showExcludeOptions}',
    );
    expect(
      row.adjustSettingsArgs.codePoint,
      0x200B,
      reason: 'the link carries the code point of the highlighted character',
    );
    expect(row.adjustSettingsArgs.reason, isA<UnicodeInvisibleReason>());
    // `getAccessibleContent` = the reason text plus the link label.
    expect(row.accessibleContent, contains('is invisible'));
    expect(row.accessibleContent, contains('Adjust settings'));
  });

  test('a link label is Adjust settings (unicodeHighlight.adjustSettings)', () {
    expect(unicodeHighlightAdjustSettingsLabel, 'Adjust settings');
  });

  test('the anchor must sit inside the highlight (Range anchor only)', () {
    final List<UnicodeHighlight> decorations = _line('a${_invisible}b');
    expect(
      UnicodeHighlighterHoverParticipant.computeSync(
        anchor: _anchor(1),
        lineDecorations: decorations,
      ),
      isEmpty,
      reason: 'startColumn 2 > anchor.startColumn 1',
    );
    // A collapsed anchor at column 3 (after the highlight) does not sit inside
    // `[2, 3)` upstream either: `anchor.range.endColumn (3) > endColumn (3)` is
    // false, but a collapsed anchor's column is the caret's insertion point
    // *after* the character, so the range that answers is the one whose
    // `endColumn >= 3` — the same highlight — exactly like the port's rule.
    expect(
      UnicodeHighlighterHoverParticipant.computeSync(
        anchor: _anchor(3),
        lineDecorations: decorations,
      ),
      hasLength(1),
      reason:
          'the caret after the character is still inside the highlight range',
    );
    expect(
      UnicodeHighlighterHoverParticipant.computeSync(
        anchor: _anchor(2),
        lineDecorations: decorations,
      ),
      hasLength(1),
    );
  });

  test('an ambiguous character renders the ASCII-confusable sentence', () {
    // `–` (EN DASH) is ambiguous with the ASCII hyphen-minus.
    final List<UnicodeHighlight> decorations = _line(_enDash);
    expect(decorations, isNotEmpty);
    final List<UnicodeHighlightHoverEntry> rows =
        UnicodeHighlighterHoverParticipant.computeSync(
          anchor: _anchor(1),
          lineDecorations: decorations,
        );
    expect(rows, hasLength(1));
    expect(
      rows.single.text,
      'The character `U+2013` "`–`" could be confused with the ASCII '
      'character `U+002d` "`-`", which is more common in source code.',
    );
    expect(
      rows.single.adjustSettingsArgs.reason.kind,
      UnicodeHighlightReasonKind.ambiguous,
    );
  });

  test('a non-basic ASCII character renders the non-basic sentence', () {
    // In an untrusted workspace `nonBasicASCII` resolves to `true`.
    final UnicodeHighlighter untrusted = UnicodeHighlighter(
      options: const UnicodeHighlightOptions(),
      workspaceTrusted: false,
    );
    final List<UnicodeHighlight> decorations = untrusted
        .highlightTarget(_InMemoryTarget('é'))
        .highlights;
    expect(decorations, isNotEmpty);
    final UnicodeHighlightHoverEntry row =
        UnicodeHighlighterHoverParticipant.computeSync(
          anchor: _anchor(1),
          lineDecorations: decorations,
        ).single;
    expect(
      row.text,
      'The character `U+00e9` "`é`" is not a basic ASCII character.',
    );
  });

  test('two identical adjacent characters are de-duplicated by reason '
      '(existedReason)', () {
    final List<UnicodeHighlight> decorations = _line('a${_invisible * 2}b');
    expect(decorations, hasLength(2));
    expect(
      UnicodeHighlighterHoverParticipant.computeSync(
        anchor: _anchor(2),
        lineDecorations: decorations,
      ),
      hasLength(1),
    );
  });

  test('distinct reasons keep their upstream row numbers from 300', () {
    final List<UnicodeHighlight> decorations = _line('a$_invisible\u2013');
    expect(decorations, hasLength(2));
    final List<UnicodeHighlightHoverEntry> rows =
        UnicodeHighlighterHoverParticipant.computeSync(
          anchor: _anchor(3),
          lineDecorations: decorations,
        );
    expect(
      rows.map((UnicodeHighlightHoverEntry r) => r.ordinal).toList(),
      <int>[300, 301],
    );
  });

  test('a plain-ASCII anchor yields no hover part', () {
    expect(
      UnicodeHighlighterHoverParticipant.computeSync(
        anchor: _anchor(3),
        lineDecorations: _line('abc'),
      ),
      isEmpty,
    );
    expect(_line('abc'), isEmpty);
    expect(
      UnicodeHighlighterHoverParticipant.computeSync(
        anchor: _anchor(1),
        lineDecorations: const <UnicodeHighlight>[],
      ),
      isEmpty,
    );
  });

  test(
    'the treble clef (astral) character range is two UTF-16 columns wide',
    () {
      final UnicodeHighlighter untrusted = UnicodeHighlighter(
        options: const UnicodeHighlightOptions(),
        workspaceTrusted: false,
      );
      final List<UnicodeHighlight> decorations = untrusted
          .highlightTarget(_InMemoryTarget('𝄞'))
          .highlights;
      expect(decorations, hasLength(1));
      expect(decorations.single.range, Range(1, 1, 1, 3));
      expect(
        UnicodeHighlighterHoverParticipant.computeSync(
          anchor: _anchor(2),
          lineDecorations: decorations,
        ).single.text,
        'The character `U+1d11e` "`𝄞`" is not a basic ASCII character.',
      );
    },
  );

  test('runAdjustSettings forwards the ShowExcludeOptions argument', () {
    final UnicodeHighlightHoverEntry row =
        UnicodeHighlighterHoverParticipant.computeSync(
          anchor: _anchor(2),
          lineDecorations: _line('a${_invisible}b'),
        ).single;
    Object? received;
    row.runAdjustSettings((Object? argument) => received = argument);
    expect(received, isA<UnicodeShowExcludeOptionsArgs>());
    expect((received! as UnicodeShowExcludeOptionsArgs).codePoint, 0x200B);
  });

  test('the hover text stays in the language layer (no UI dependency)', () {
    // `unicodeHighlightHoverText` is the participant's only text source.
    expect(
      unicodeHighlightHoverText(_invisible, const UnicodeInvisibleReason()),
      'The character `U+200b` is invisible.',
    );
    expect(unicodeHighlightHoverText(_invisible, null), isEmpty);
  });
}
