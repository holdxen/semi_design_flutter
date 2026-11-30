// 1:1 replay of editor/browser/editorBrowser.ts runtime surface.
// Truth: tool/ts2dart/_batch468_truth.cjs -> batch468_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/editor/browser/editor_browser.dart'
    show
        ContentWidgetPositionPreference,
        DiffEditorState,
        MouseTargetType,
        OverlayWidgetPositionPreference,
        getCodeEditor,
        getIEditor,
        isCodeEditor,
        isCompositeEditor,
        isDiffEditor,
        isIOverlayWidgetPositionCoordinates;
import '../lib/src/monaco/editor/common/editor_common.dart' show EditorType;

Map<String, dynamic> _truth() => (jsonDecode(File('tool/ts2dart/batch468_truth.json')
        .readAsStringSync()) as Map<String, dynamic>);

class _CodeEditor {
  String getEditorType() => EditorType.ICodeEditor;
}

class _DiffEditor {
  String getEditorType() => EditorType.IDiffEditor;
  final _CodeEditor modified = _CodeEditor();
  Object getModifiedEditor() => modified;
}

class _Coords {
  _Coords(this.top, this.left);
  final num top;
  final num left;
}

class _Composite {
  final Object activeCodeEditor = _CodeEditor();
  void onDidChangeActiveEditor() {}
}

void main() {
  final truth = _truth();
  final Map<String, dynamic> expected = <String, dynamic>{
    for (final raw in (truth['cases'] as List)) (raw as List)[0] as String: raw[1],
  };

  final _CodeEditor codeEditor = _CodeEditor();
  final _DiffEditor diffEditor = _DiffEditor();
  final _Composite composite = _Composite();

  test('editorBrowser runtime surface matches the real TS results', () {
    final Map<String, Object?> actual = <String, Object?>{
      'isCodeEditor_null': isCodeEditor(null),
      'isCodeEditor_plain': isCodeEditor(Object()),
      'isCodeEditor_code': isCodeEditor(codeEditor),
      'isDiffEditor_diff': isDiffEditor(diffEditor),
      'isDiffEditor_code': isDiffEditor(codeEditor),
      'isCompositeEditor_composite': isCompositeEditor(composite),
      'isCompositeEditor_plain': isCompositeEditor(Object()),
      'getCodeEditor_code': identical(getCodeEditor(codeEditor), codeEditor),
      'getCodeEditor_diff': identical(getCodeEditor(diffEditor), diffEditor.modified),
      'getCodeEditor_composite':
          identical(getCodeEditor(composite), composite.activeCodeEditor),
      'getCodeEditor_null': getCodeEditor(null),
      'getIEditor_code': identical(getIEditor(codeEditor), codeEditor),
      'getIEditor_null': getIEditor(null),
      'isCoords_yes': isIOverlayWidgetPositionCoordinates(_Coords(1, 2)),
      'isCoords_no': isIOverlayWidgetPositionCoordinates(<String, int>{
        'top': 1,
      }),
      'ContentWidgetPositionPreference': <String, int>{
        'EXACT': ContentWidgetPositionPreference.EXACT,
        'ABOVE': ContentWidgetPositionPreference.ABOVE,
        'BELOW': ContentWidgetPositionPreference.BELOW,
      },
      'OverlayWidgetPositionPreference': <String, int>{
        'TOP_RIGHT_CORNER': OverlayWidgetPositionPreference.TOP_RIGHT_CORNER,
        'BOTTOM_RIGHT_CORNER':
            OverlayWidgetPositionPreference.BOTTOM_RIGHT_CORNER,
        'TOP_CENTER': OverlayWidgetPositionPreference.TOP_CENTER,
      },
      'MouseTargetType': <String, int>{
        'UNKNOWN': MouseTargetType.UNKNOWN,
        'TEXTAREA': MouseTargetType.TEXTAREA,
        'GUTTER_GLYPH_MARGIN': MouseTargetType.GUTTER_GLYPH_MARGIN,
        'GUTTER_LINE_NUMBERS': MouseTargetType.GUTTER_LINE_NUMBERS,
        'GUTTER_LINE_DECORATIONS': MouseTargetType.GUTTER_LINE_DECORATIONS,
        'GUTTER_VIEW_ZONE': MouseTargetType.GUTTER_VIEW_ZONE,
        'CONTENT_TEXT': MouseTargetType.CONTENT_TEXT,
        'CONTENT_EMPTY': MouseTargetType.CONTENT_EMPTY,
        'CONTENT_VIEW_ZONE': MouseTargetType.CONTENT_VIEW_ZONE,
        'CONTENT_WIDGET': MouseTargetType.CONTENT_WIDGET,
        'OVERVIEW_RULER': MouseTargetType.OVERVIEW_RULER,
        'SCROLLBAR': MouseTargetType.SCROLLBAR,
        'OVERLAY_WIDGET': MouseTargetType.OVERLAY_WIDGET,
        'OUTSIDE_EDITOR': MouseTargetType.OUTSIDE_EDITOR,
      },
      'DiffEditorState': <String, int>{
        'Idle': DiffEditorState.Idle,
        'ComputingDiff': DiffEditorState.ComputingDiff,
        'DiffComputed': DiffEditorState.DiffComputed,
      },
    };

    for (final entry in expected.entries) {
      expect(actual[entry.key], entry.value, reason: entry.key);
    }
    expect(actual.length, expected.length);
  });
}
