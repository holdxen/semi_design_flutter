import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_builtin_themes.dart';

void main() {
  setUp(MonacoThemes.resetForTesting);
  tearDown(MonacoThemes.resetForTesting);

  test('facade exposes high-contrast auto-detection and reports the signal', () {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);

    expect(monaco.autoDetectHighContrast, isTrue);
    expect(monaco.isHighContrastActive, isFalse);

    monaco.setTheme('vs-dark');
    monaco.setHighContrastActive(true);
    expect(monaco.isHighContrastActive, isTrue);
    expect(MonacoThemes.currentTheme.id, 'hc-black');

    monaco.setHighContrastActive(false);
    expect(monaco.isHighContrastActive, isFalse);
    expect(MonacoThemes.currentTheme.id, 'vs-dark');
  });

  test('facade high-contrast toggle preserves and restores the original theme', () {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);

    monaco.setTheme('vs');
    monaco.toggleHighContrast();
    expect(MonacoThemes.currentTheme.id, 'hc-light');
    expect(MonacoThemes.currentTheme.isHighContrast, isTrue);

    monaco.toggleHighContrast();
    expect(MonacoThemes.currentTheme.id, 'vs');
    expect(MonacoThemes.currentTheme.isHighContrast, isFalse);
  });

  test('facade can turn off automatic high-contrast switching', () {
    final Monaco monaco = Monaco();
    addTearDown(monaco.dispose);

    monaco.setTheme('vs');
    monaco.setAutoDetectHighContrast(false);
    expect(monaco.autoDetectHighContrast, isFalse);

    monaco.setHighContrastActive(true);
    expect(monaco.isHighContrastActive, isTrue);
    expect(MonacoThemes.currentTheme.id, 'vs');
  });
}
