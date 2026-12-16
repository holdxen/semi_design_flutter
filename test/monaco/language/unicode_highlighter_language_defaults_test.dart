// Language-scoped defaults for `editor.unicodeHighlight.*`.
//
// Upstream reference (VS Code @ bfbf12b35b9):
//   * `src/vs/editor/common/languages/modesRegistry.ts` registers
//     `'[plaintext]': { 'editor.unicodeHighlight.ambiguousCharacters': false,
//     'editor.unicodeHighlight.invisibleCharacters': false }` as a default
//     configuration override. `nonBasicASCII` and `includeComments` keep their
//     `inUntrustedWorkspace` value.
//   * Language-specific configuration overrides the base editor option value.
//
// The Dart side exposes this as [unicodeHighlightLanguageDefaults] /
// [unicodeHighlightConfigForLanguage] and reads it through
// `UnicodeHighlightOptions.fromOptionValue(optionValue('unicodeHighlight'),
// languageId: ...)` in `SemiCodeEditor`.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/language/unicode_highlighter.dart';

void main() {
  group('unicodeHighlightLanguageDefaults', () {
    test('plaintext and diff disable ambiguous and invisible highlighting', () {
      expect(unicodeHighlightLanguageDefaults['plaintext'], <String, Object?>{
        'ambiguousCharacters': false,
        'invisibleCharacters': false,
      });
      expect(unicodeHighlightLanguageDefaults['diff'], <String, Object?>{
        'ambiguousCharacters': false,
        'invisibleCharacters': false,
      });
      // No other language gets an implicit override.
      expect(unicodeHighlightLanguageDefaults.keys.toSet(), <String>{
        'plaintext',
        'diff',
      });
    });

    test('language overrides win over explicit base values', () {
      final Map<String, Object?> merged = unicodeHighlightConfigForLanguage(
        const <String, Object?>{
          'invisibleCharacters': true,
          'ambiguousCharacters': true,
          'includeComments': true,
        },
        languageId: 'plaintext',
      );
      expect(merged['invisibleCharacters'], isFalse);
      expect(merged['ambiguousCharacters'], isFalse);
      // Upstream's plaintext override does not touch includeComments.
      expect(merged['includeComments'], isTrue);
      // The base map is not mutated.
      expect(
        unicodeHighlightConfigForLanguage(const <String, Object?>{
          'invisibleCharacters': true,
        }, languageId: 'json'),
        <String, Object?>{'invisibleCharacters': true},
      );
    });
  });

  group('UnicodeHighlightOptions.fromOptionValue', () {
    const Map<String, Object?> registryDefault = <String, Object?>{
      'nonBasicASCII': 'inUntrustedWorkspace',
      'invisibleCharacters': true,
      'ambiguousCharacters': true,
      'includeComments': 'inUntrustedWorkspace',
      'includeStrings': true,
      'allowedCharacters': <String, Object?>{},
      'allowedLocales': <String, Object?>{'_os': true, '_vscode': true},
    };

    test('plaintext resolves to the disabled state in a trusted workspace', () {
      final UnicodeHighlightOptions plain =
          UnicodeHighlightOptions.fromOptionValue(
            registryDefault,
            languageId: 'plaintext',
          );
      expect(plain.ambiguousCharacters, isFalse);
      expect(plain.invisibleCharacters, isFalse);
      expect(plain.nonBasicASCII, UnicodeHighlightToggle.inUntrustedWorkspace);
      expect(
        plain.includeComments,
        UnicodeHighlightToggle.inUntrustedWorkspace,
      );
      expect(plain.includeStrings, UnicodeHighlightToggle.enabled);
      final ResolvedUnicodeHighlightOptions resolved = plain.resolve();
      expect(resolved.isEnabled, isFalse);
    });

    test('a normal language keeps the registry defaults', () {
      final UnicodeHighlightOptions json =
          UnicodeHighlightOptions.fromOptionValue(
            registryDefault,
            languageId: 'json',
          );
      expect(json.ambiguousCharacters, isTrue);
      expect(json.invisibleCharacters, isTrue);
      expect(json.nonBasicASCII, UnicodeHighlightToggle.inUntrustedWorkspace);
      final ResolvedUnicodeHighlightOptions resolved = json.resolve();
      expect(resolved.isEnabled, isTrue);
      expect(resolved.nonBasicASCII, isFalse);
      expect(resolved.includeComments, isFalse);
      expect(resolved.includeStrings, isTrue);
    });

    test('malformed and missing values fall back to defaults', () {
      final UnicodeHighlightOptions options =
          UnicodeHighlightOptions.fromOptionValue(
            'not a map',
            languageId: 'dart',
          );
      expect(options.ambiguousCharacters, isTrue);
      expect(options.invisibleCharacters, isTrue);
      expect(options.allowedLocales, <String>{'_os', '_vscode'});
    });

    test(
      'severity is read from the option value and language merge keeps it',
      () {
        final UnicodeHighlightOptions options =
            UnicodeHighlightOptions.fromOptionValue(const <String, Object?>{
              'severity': 'error',
            }, languageId: 'plaintext');
        expect(options.severity, UnicodeHighlightSeverity.error);
        expect(options.resolve().severity, UnicodeHighlightSeverity.error);
      },
    );
  });
}
