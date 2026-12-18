// Copy / accessible content expectations for the hover copy button.
//
// Upstream sources (used as the expectation, never the port):
//  * `src/vs/editor/contrib/hover/browser/hoverCopyButton.ts`
//      `HoverCopyButton`: a `SimpleButton` labelled `localize('hover.copy',
//      "Copy")` with `Codicon.copy`; clicking it writes `this._getContent()` to
//      the clipboard and announces `localize('hover.copied', "Copied to
//      clipboard")` through `aria.status`. An empty content is not written.
//  * `src/vs/editor/contrib/hover/browser/markdownHoverParticipant.ts`
//      `MarkdownRenderedHoverParts.getAccessibleContent`:
//      `hoverElement.innerText.replace(/[^\S\n\r]+/gu, ' ')`;
//      `getCopyContent`: `hoverPart.copyContent ?? getAccessibleContent(...)`;
//      `MarkdownHover.copyContent` is the optional per-part copy override.
//  * `src/vs/editor/contrib/hover/browser/contentHoverRendered.ts`
//      `_createListenersForPart` installs the button per rendered part with
//      `renderedPart.participant.getCopyContent(hoverPart) ??
//      participant.getAccessibleContent(hoverPart)`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/hover.dart';

MonacoHoverPart _part(
  String contents, {
  int ordinal = 0,
  String? copyContent,
}) => MonacoHoverPart(
  contents: contents,
  ordinal: ordinal,
  copyContent: copyContent,
);

void main() {
  group('HoverCopyButton strings', () {
    test('label, announcement and icon match hoverCopyButton.ts', () {
      expect(monacoHoverCopyLabel, 'Copy');
      expect(monacoHoverCopiedAnnouncement, 'Copied to clipboard');
      expect(monacoHoverCopyIcon, 'copy');
    });
  });

  group('getAccessibleContent', () {
    test('collapses non-newline whitespace runs to one space', () {
      // `[^\S\n\r]+` -> ' ', newlines kept.
      expect(monacoHoverAccessibleContent('a  \t b'), 'a b');
      expect(monacoHoverAccessibleContent('a\n\nb'), 'a\n\nb');
      expect(monacoHoverAccessibleContent('  leading'), ' leading');
    });

    test('normalizes whatever text the rendered row reports', () {
      // The helper only normalizes the row's reported `innerText`; it must not
      // trim or invent text (upstream's regex does not strip edge whitespace).
      expect(monacoHoverAccessibleContent('x\u00a0y'), 'x y');
      expect(monacoHoverAccessibleContent(' tip\n'), ' tip\n');
    });
  });

  group('getCopyContent', () {
    test('returns the part copyContent when set', () {
      final List<MonacoHoverPart> parts = <MonacoHoverPart>[
        _part('visible', copyContent: 'raw copy payload'),
      ];
      expect(monacoHoverCopyContent(parts, 0, 'visible'), 'raw copy payload');
    });

    test('falls back to the accessible content', () {
      final List<MonacoHoverPart> parts = <MonacoHoverPart>[_part('visible')];
      expect(monacoHoverCopyContent(parts, 0, 'visible text'), 'visible text');
    });

    test('is undefined for an index that is not a rendered row', () {
      final List<MonacoHoverPart> parts = <MonacoHoverPart>[_part('visible')];
      expect(monacoHoverCopyContent(parts, -1, 'x'), isNull);
      expect(monacoHoverCopyContent(parts, 1, 'x'), isNull);
    });
  });

  group('HoverCopyButton._copyContent guard', () {
    test('writes only non-empty content', () {
      expect(monacoHoverCopiesContent('text'), isTrue);
      expect(monacoHoverCopiesContent(''), isFalse);
      expect(monacoHoverCopiesContent(null), isFalse);
    });
  });
}
