// Upstream-derived audit for `editor.cursorStyle` (`EditorOption.cursorStyle`).
//
// 1:1 references:
//   * `src/vs/editor/common/config/editorOptions.ts:1635-1659`
//     `TextEditorCursorStyle` (Line=1, Block=2, Underline=3, LineThin=4,
//     BlockOutline=5, UnderlineThin=6);
//   * `editorOptions.ts:1665-1690` `cursorStyleToString` / `cursorStyleFromString`;
//   * `editorOptions.ts:1452-1459` `EditorEnumOption.validate` — non-string or a
//     string outside `_allowedValues` returns `defaultValue` (`TextEditorCursorStyle.Line`);
//   * `editorOptions.ts:6384-6390` registration: default `'line'`, allowed
//     `['line', 'block', 'underline', 'line-thin', 'block-outline', 'underline-thin']`.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_cursor_style.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_editor_view.dart';

/// One row of the upstream `TextEditorCursorStyle` ↔ string ↔ port mapping table.
class _Case {
  const _Case(this.monacoStyle, this.value, this.name, this.cursorStyle);
  final MonacoCursorStyle monacoStyle;
  final int value;
  final String name;
  final EditorCursorStyle cursorStyle;
}

const List<_Case> _cases = <_Case>[
  _Case(MonacoCursorStyle.line, 1, 'line', EditorCursorStyle.line),
  _Case(MonacoCursorStyle.block, 2, 'block', EditorCursorStyle.block),
  _Case(
    MonacoCursorStyle.underline,
    3,
    'underline',
    EditorCursorStyle.underline,
  ),
  _Case(MonacoCursorStyle.lineThin, 4, 'line-thin', EditorCursorStyle.lineThin),
  _Case(
    MonacoCursorStyle.blockOutline,
    5,
    'block-outline',
    EditorCursorStyle.blockOutline,
  ),
  _Case(
    MonacoCursorStyle.underlineThin,
    6,
    'underline-thin',
    EditorCursorStyle.underlineThin,
  ),
];

Widget _host(Widget child) => MaterialApp(
  home: Directionality(
    textDirection: TextDirection.ltr,
    child: Align(
      alignment: Alignment.topLeft,
      child: SizedBox(width: 500, height: 300, child: child),
    ),
  ),
);

void main() {
  group('cursorStyle registration and defaults (editorOptions.ts:6384-6390)', () {
    test('EditorCursorStyle has exactly the six upstream styles', () {
      expect(EditorCursorStyle.values, hasLength(6));
      expect(EditorCursorStyle.values.toSet(), <EditorCursorStyle>{
        for (final _Case c in _cases) c.cursorStyle,
      });
    });

    test('default is line: MonacoCursorStyle.line, monacoValue 1, string line', () {
      // Upstream `TextEditorCursorStyle.Line` default (string `'line'`); the
      // captured reference (`docs/monaco_parity/reference/options.json`) stores
      // the numeric enum value `1`, matching `MonacoEditorOptions.optionValue`.
      final MonacoEditorOptions defaults = MonacoEditorOptions.defaults;
      expect(defaults.cursorStyle, MonacoCursorStyle.line);
      expect(defaults.cursorStyle.monacoValue, 1);
      expect(defaults.optionValue('cursorStyle'), 1);
      expect(editorCursorStyleToString(EditorCursorStyle.line), 'line');
      expect(editorCursorStyleFromString('line'), EditorCursorStyle.line);
    });
  });

  group('cursorStyleToString / cursorStyleFromString round-trip', () {
    for (final _Case c in _cases) {
      test(
        '"${c.name}" maps to ${c.cursorStyle.name} and numeric ${c.value}',
        () {
          expect(editorCursorStyleFromString(c.name), c.cursorStyle);
          expect(editorCursorStyleToString(c.cursorStyle), c.name);
          expect(c.monacoStyle.monacoValue, c.value);
          expect(c.monacoStyle.name, c.cursorStyle.name);
        },
      );
    }

    test('toString is a bijection onto the six allowed strings', () {
      final Set<String> names = <String>{
        for (final EditorCursorStyle style in EditorCursorStyle.values)
          editorCursorStyleToString(style),
      };
      expect(names, <String>{
        'line',
        'block',
        'underline',
        'line-thin',
        'block-outline',
        'underline-thin',
      });
      for (final String name in names) {
        expect(
          editorCursorStyleToString(editorCursorStyleFromString(name)),
          name,
        );
      }
    });
  });

  group('EditorEnumOption.validate fallback (editorOptions.ts:1452-1459)', () {
    for (final Object? invalid in <Object?>[
      '',
      'LINE',
      'Line',
      'lineThin',
      'line-thin ',
      'overtype',
      'solid',
      'block-outline-style',
      null,
      1,
      2,
      0,
      true,
      false,
    ]) {
      test(
        'input ${invalid == null ? 'null' : '$invalid (${invalid.runtimeType})'} falls back to line',
        () {
          final EditorCursorStyle resolved = editorCursorStyleFromString(
            invalid,
          );
          expect(resolved, EditorCursorStyle.line);
          expect(editorCursorStyleToString(resolved), 'line');
        },
      );
    }
  });

  group('MonacoEditorOptions cursorStyle optionValue and copyWith', () {
    test(
      'copyWith(cursorStyle:) updates optionValue to 1..6 and keeps others',
      () {
        final MonacoEditorOptions base = MonacoEditorOptions.defaults;
        for (final _Case c in _cases) {
          final MonacoEditorOptions next = base.copyWith(
            cursorStyle: c.monacoStyle,
          );
          expect(next.cursorStyle, c.monacoStyle);
          expect(next.optionValue('cursorStyle'), c.value);
          expect(next.fontSize, base.fontSize);
          expect(next.cursorWidth, base.cursorWidth);
        }
      },
    );
  });

  testWidgets(
    'SemiCodeEditor maps all six MonacoCursorStyle values to EditorCursorStyle 1:1',
    (WidgetTester tester) async {
      final List<MonacoEditorController> controllers = <MonacoEditorController>[
        for (final _Case c in _cases)
          MonacoEditorController(
            text: 'abc',
            options: MonacoEditorOptions.defaults.copyWith(
              cursorStyle: c.monacoStyle,
            ),
          ),
      ];
      addTearDown(() {
        for (final MonacoEditorController c in controllers) {
          c.dispose();
        }
      });

      for (int i = 0; i < controllers.length; i++) {
        await tester.pumpWidget(
          _host(SemiCodeEditor(controller: controllers[i])),
        );
        await tester.pump();
        final MonacoEditorView view = tester.widget<MonacoEditorView>(
          find.byType(MonacoEditorView),
        );
        expect(
          view.cursorStyle,
          _cases[i].cursorStyle,
          reason:
              '${_cases[i].name} should reach MonacoEditorView as ${_cases[i].cursorStyle.name}',
        );
      }
    },
  );
}
