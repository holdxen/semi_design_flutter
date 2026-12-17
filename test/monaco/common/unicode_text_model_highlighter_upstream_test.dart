// Upstream: `src/vs/editor/test/common/services/unicodeTextModelHighlighter.test.ts`
// Baseline: VS Code `bfbf12b35b9978b92b2d341e81ade49f2b18c68c`.
//
// Dart target: `UnicodeTextModelHighlighter.computeUnicodeHighlights` and
// `UnicodeHighlightOptions` (`lib/src/monaco/language/unicode_highlighter.dart`,
// the port of `src/vs/editor/common/services/unicodeTextModelHighlighter.ts`).
//
// Upstream builds a `TextModel` and passes already-resolved
// `UnicodeHighlighterOptions`; this port exposes the same split (raw options →
// `resolve()`, then `ResolvedUnicodeHighlightOptions` to the computer), and
// accepts any `UnicodeCharacterSearcherTarget` (the `Document` wrapper is used
// here instead of a `TextModel`). The resolved option values are exactly the
// upstream literals:
//   allowedCodePoints: []      → allowedCharacters: {}
//   allowedLocales: []         → allowedLocales: {}
//   ambiguousCharacters: true, invisibleCharacters: true
//   includeComments: false,    includeStrings: false, nonBasicASCII: false
//
// The upstream text literal contains U+00A0 between the words (verified in the
// upstream source bytes), and the expected object (`ambiguousCharacterCount`,
// `hasMore`, `invisibleCharacterCount`, `nonBasicAsciiCharacterCount`,
// `ranges` as `Range.toString()`) is copied verbatim. The single upstream
// `test(...)` case is ported.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

void main() {
  group('UnicodeTextModelHighlighter '
      '(upstream common/services/unicodeTextModelHighlighter.test.ts)', () {
    test('computeUnicodeHighlights (#168068)', () {
      // Upstream template literal: "\n\tFor\u00A0å\u00A0gi\u00A0et\u00A0eksempel\n".
      const String text =
          '\n\tFor\u00A0å\u00A0gi\u00A0et\u00A0eksempel\n';

      final UnicodeHighlightOptions options = UnicodeHighlightOptions(
        nonBasicASCII: UnicodeHighlightToggle.disabled,
        invisibleCharacters: true,
        ambiguousCharacters: true,
        includeComments: UnicodeHighlightToggle.disabled,
        includeStrings: UnicodeHighlightToggle.disabled,
        allowedCharacters: const <String>{},
        allowedLocales: const <String>{},
      );
      final ResolvedUnicodeHighlightOptions resolvedOptions =
          options.resolve(workspaceTrusted: true);

      final Document document = Document.create(text);
      final UnicodeHighlightsResult r =
          UnicodeTextModelHighlighter.computeUnicodeHighlights(
        DocumentUnicodeCharacterSearcherTarget(document),
        resolvedOptions,
      );

      expect(r.ambiguousCharacterCount, 0);
      expect(r.hasMore, false);
      expect(r.invisibleCharacterCount, 4);
      expect(r.nonBasicAsciiCharacterCount, 0);
      // Upstream maps `r.ranges` through `Range.lift(r).toString()`.
      expect(
        r.ranges.map((Range range) => range.toString()).toList(),
        <String>[
          '[2,5 -> 2,6]',
          '[2,7 -> 2,8]',
          '[2,10 -> 2,11]',
          '[2,13 -> 2,14]',
        ],
      );
      document.dispose();
    });
  });
}
