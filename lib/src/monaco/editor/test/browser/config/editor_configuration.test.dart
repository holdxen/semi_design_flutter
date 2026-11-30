// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/config/editorConfiguration.test.ts
// @bfbf12b (468 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../common/config/editor_configuration_schema.dart' show editorConfiguration;
import '../../../browser/config/editor_configuration.dart'
    show EditorOptionsByName;
import '../../../browser/config/migrate_options.dart' show migrateOptions;
import '../../../browser/config/tab_focus.dart' show TabFocus;
import '../../../common/config/editor_options.dart' show EditorOption;
import '../../../common/config/editor_zoom.dart' show EditorZoom;
import './test_configuration.dart'
    show
        TestCodeEditorCreationOptions,
        TestConfiguration;

TestCodeEditorCreationOptions _opts([
  Map<String, Object?> values = const <String, Object?>{},
]) {
  final TestCodeEditorCreationOptions options = TestCodeEditorCreationOptions();
  values.forEach(options.write);
  return options;
}

void _expect(Object? actual, Object? expected, String reason) {
  if (actual.toString() != expected.toString()) {
    throw StateError('$reason: $actual != $expected');
  }
}

void runAll() {
  editorConfiguration; // force editor option registry initialization
  final int zoomLevel = EditorZoom.getZoomLevel();
  try {
    final List<List<Object>> cases = <List<Object>>[
      <Object>[0, 0],
      <Object>[5, 5],
      <Object>[-1, -1],
      <Object>[9, 9],
      <Object>[-9, -5],
      <Object>[20, 20],
      <Object>[-10, -5],
    ];
    for (final List<Object> c in cases) {
      EditorZoom.setZoomLevel(c[0] as int);
      _expect(EditorZoom.getZoomLevel(), c[1], 'zoom ${c[0]}');
    }
  } finally {
    EditorZoom.setZoomLevel(zoomLevel);
  }

  final bool originalTabFocus = TabFocus.getTabFocusMode();
  try {
    TabFocus.setTabFocusMode(true);
    final List<TestConfiguration> configs = <TestConfiguration>[
      TestConfiguration(_opts()),
      TestConfiguration(_opts(<String, Object?>{'tabFocusMode': false})),
      TestConfiguration(_opts(<String, Object?>{'tabFocusMode': true})),
    ];
    final List<Object?> initialValues = configs
        .map((TestConfiguration c) => c.options.get(EditorOption.tabFocusMode))
        .toList();
    _expect(initialValues, <Object?>[true, true, true], 'tabFocus initial');
    for (final TestConfiguration c in configs) {
      c.dispose();
    }
  } finally {
    TabFocus.setTabFocusMode(originalTabFocus);
  }

  final List<List<Object>> migrations = <List<Object>>[
    <Object>[<String, Object?>{'wordWrap': 'on'}, <String, Object?>{'wordWrap': 'on'}],
    <Object>[<String, Object?>{'wordWrap': 'off'}, <String, Object?>{'wordWrap': 'off'}],
    <Object>[<String, Object?>{'lineNumbers': true}, <String, Object?>{'lineNumbers': 'on'}],
    <Object>[<String, Object?>{'lineNumbers': false}, <String, Object?>{'lineNumbers': 'off'}],
    <Object>[<String, Object?>{'autoClosingBrackets': false}, <String, Object?>{'autoClosingBrackets': 'never', 'autoClosingQuotes': 'never', 'autoSurround': 'never'}],
    <Object>[<String, Object?>{'cursorBlinking': 'visible'}, <String, Object?>{'cursorBlinking': 'solid'}],
    <Object>[<String, Object?>{'renderWhitespace': true}, <String, Object?>{'renderWhitespace': 'boundary'}],
    <Object>[<String, Object?>{'renderWhitespace': false}, <String, Object?>{'renderWhitespace': 'none'}],
    <Object>[<String, Object?>{'renderLineHighlight': true}, <String, Object?>{'renderLineHighlight': 'line'}],
    <Object>[<String, Object?>{'renderLineHighlight': false}, <String, Object?>{'renderLineHighlight': 'none'}],
    <Object>[<String, Object?>{'acceptSuggestionOnEnter': true}, <String, Object?>{'acceptSuggestionOnEnter': 'on'}],
    <Object>[<String, Object?>{'acceptSuggestionOnEnter': false}, <String, Object?>{'acceptSuggestionOnEnter': 'off'}],
    <Object>[<String, Object?>{'tabCompletion': true}, <String, Object?>{'tabCompletion': 'onlySnippets'}],
    <Object>[<String, Object?>{'tabCompletion': false}, <String, Object?>{'tabCompletion': 'off'}],
    <Object>[<String, Object?>{'quickSuggestions': true}, <String, Object?>{'quickSuggestions': <String, Object?>{'comments': 'on', 'strings': 'on', 'other': 'on'}}],
    <Object>[<String, Object?>{'quickSuggestions': false}, <String, Object?>{'quickSuggestions': <String, Object?>{'comments': 'off', 'strings': 'off', 'other': 'off'}}],
    <Object>[<String, Object?>{'hover': true}, <String, Object?>{'hover': <String, Object?>{'enabled': 'on'}}],
    <Object>[<String, Object?>{'hover': false}, <String, Object?>{'hover': <String, Object?>{'enabled': 'off'}}],
    <Object>[<String, Object?>{'parameterHints': true}, <String, Object?>{'parameterHints': <String, Object?>{'enabled': true}}],
    <Object>[<String, Object?>{'parameterHints': false}, <String, Object?>{'parameterHints': <String, Object?>{'enabled': false}}],
    <Object>[<String, Object?>{'autoIndent': true}, <String, Object?>{'autoIndent': 'full'}],
    <Object>[<String, Object?>{'autoIndent': false}, <String, Object?>{'autoIndent': 'advanced'}],
    <Object>[<String, Object?>{'matchBrackets': true}, <String, Object?>{'matchBrackets': 'always'}],
    <Object>[<String, Object?>{'matchBrackets': false}, <String, Object?>{'matchBrackets': 'never'}],
  ];
  for (final List<Object> c in migrations) {
    final Map<String, Object?> options =
        Map<String, Object?>.from(c[0] as Map<String, Object?>);
    migrateOptions(options);
    _expect(options, c[1], 'migrate ${c[0]}');
  }
}
