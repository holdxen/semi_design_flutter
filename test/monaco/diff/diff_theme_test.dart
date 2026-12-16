import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/diff/editor/diff_theme.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/semi_code_view.dart'
    show SemiCodeTheme;

void main() {
  test('diff theme resolves Monaco diff color ids from the active theme', () {
    final SemiCodeTheme editorTheme = SemiCodeTheme.fromThemeColors(
      <String, int>{
        'editor.background': 0xFF101010,
        'editor.foreground': 0xFFE0E0E0,
        'diffEditor.insertedLineBackground': 0x33223344,
        'diffEditor.removedLineBackground': 0x33445566,
        'diffEditor.insertedTextBackground': 0x55778899,
        'diffEditor.removedTextBackground': 0x55AABBCC,
        'diffEditor.diagonalFill': 0x11334455,
        'diffEditor.border': 0xFF998877,
        'diffEditor.unchangedRegionBackground': 0xFF202122,
        'diffEditor.unchangedRegionForeground': 0xFFADBEEF,
        'diffEditorGutter.insertedLineBackground': 0x33456789,
        'diffEditorGutter.removedLineBackground': 0x33432109,
        'diffEditorOverview.insertedForeground': 0xFF123456,
        'diffEditorOverview.removedForeground': 0xFF654321,
      },
    );

    final SemiDiffTheme resolved = SemiDiffTheme.of(editorTheme);
    expect(resolved.insertedLine, const Color(0x33223344));
    expect(resolved.removedLine, const Color(0x33445566));
    expect(resolved.insertedText, const Color(0x55778899));
    expect(resolved.removedText, const Color(0x55AABBCC));
    expect(resolved.diagonalFill, const Color(0x11334455));
    expect(resolved.border, const Color(0xFF998877));
    expect(resolved.unchangedRegionBackground, const Color(0xFF202122));
    expect(resolved.unchangedRegionForeground, const Color(0xFFADBEEF));
    expect(resolved.gutterInserted, const Color(0x33456789));
    expect(resolved.gutterRemoved, const Color(0x33432109));
    expect(resolved.overviewInserted, const Color(0xFF123456));
    expect(resolved.overviewRemoved, const Color(0xFF654321));
  });
}
