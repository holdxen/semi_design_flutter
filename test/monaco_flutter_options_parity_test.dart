import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';

void main() {
  test('font ligatures enable liga/calt features', () {
    const MonacoEditorOptions plain = MonacoEditorOptions();
    expect(plain.textStyle.fontFeatures, isNull);

    const MonacoEditorOptions ligatures =
        MonacoEditorOptions(fontLigatures: true);
    final Set<String> features = ligatures.textStyle.fontFeatures!
        .map((FontFeature f) => f.feature)
        .toSet();
    expect(features, containsAll(<String>['liga', 'calt']));
  });

  test('cursor geometry follows Monaco cursorStyle / cursorWidth', () {
    Rect rect(MonacoCursorStyle style, {double width = 0}) =>
        CursorLayer.caretRect(
          style: style,
          x: 10,
          y: 20,
          lineHeight: 18,
          advance: 9,
          cursorWidth: width,
        );

    expect(rect(MonacoCursorStyle.line), const Rect.fromLTWH(10, 20, 1.5, 18));
    expect(rect(MonacoCursorStyle.lineThin).width, 1);
    expect(rect(MonacoCursorStyle.block).width, 9);
    expect(rect(MonacoCursorStyle.blockOutline).width, 9);
    expect(rect(MonacoCursorStyle.underline),
        const Rect.fromLTWH(10, 36, 9, 2));
    expect(rect(MonacoCursorStyle.underlineThin).height, 1);
    expect(rect(MonacoCursorStyle.line, width: 3).width, 3);
  });

  test('relative line numbers show distance from the active line', () {
    expect(GutterLayer.labelFor(1, 3, true), '2');
    expect(GutterLayer.labelFor(3, 3, true), '3');
    expect(GutterLayer.labelFor(10, 3, true), '7');
    expect(GutterLayer.labelFor(7, 3, false), '7');
  });

  testWidgets('every cursor style and highlight mode paints safely',
      (tester) async {
    for (final MonacoCursorStyle style in MonacoCursorStyle.values) {
      for (final MonacoLineHighlight mode in MonacoLineHighlight.values) {
        final MonacoEditorController c = MonacoEditorController(
          text: 'void main() {\n  print("hi");\n}\n',
          options: MonacoEditorOptions(
            cursorBlinking: false,
            cursorStyle: style,
            cursorWidth: 3,
            relativeLineNumbers: true,
            renderLineHighlight: mode,
            showMinimap: true,
          ),
        );
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: SizedBox(
                width: 400, height: 160, child: MonacoEditor(controller: c)),
          ),
        ));
        await tester.pump();
        expect(tester.takeException(), isNull,
            reason: 'style=$style mode=$mode');
        await tester.pumpWidget(const SizedBox());
        c.dispose();
      }
    }
  });

  test('copyWith carries the new parity options', () {
    const MonacoEditorOptions base = MonacoEditorOptions();
    final MonacoEditorOptions copy = base.copyWith(
      cursorStyle: MonacoCursorStyle.block,
      cursorWidth: 2,
      fontLigatures: true,
      relativeLineNumbers: true,
      renderLineHighlight: MonacoLineHighlight.all,
    );
    expect(copy.cursorStyle, MonacoCursorStyle.block);
    expect(copy.cursorWidth, 2);
    expect(copy.fontLigatures, isTrue);
    expect(copy.relativeLineNumbers, isTrue);
    expect(copy.renderLineHighlight, MonacoLineHighlight.all);
  });
}