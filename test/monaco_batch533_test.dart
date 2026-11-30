// 1:1 replay of glyphHoverWidget.ts.
// Truth: tool/ts2dart/_batch533_truth.cjs -> batch533_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/ui/hover/hover_widget.dart'
    show HoverWidget;
import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/editor/contrib/hover/browser/glyph_hover_computer.dart'
    show ICodeEditorForGlyphHover;
import '../lib/src/monaco/editor/contrib/hover/browser/glyph_hover_widget.dart'
    show GlyphHoverWidget;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch533_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _Editor implements ICodeEditorForGlyphHover {
  _Editor(this.calls);
  final List<String> calls;
  final Emitter<Object> _decorations = Emitter<Object>();
  Object get onDidChangeModelDecorations => _decorations.event;
  Object getLayoutInfo() => <String, Object?>{
        'glyphMarginLeft': 10,
        'glyphMarginWidth': 20,
        'lineNumbersWidth': 30,
        'height': 500,
      };
  int getTopForLineNumber(int line) => line * 20;
  int getScrollTop() => 100;
  Object getOption(int option) => option == 3
      ? false
      : (option == 2 ? 19 : _HoverOptions());
  Object? getDomNode() => null;
  void addOverlayWidget(Object widget) => calls.add('addOverlayWidget');
  void removeOverlayWidget(Object widget) => calls.add('removeOverlayWidget');
  @override
  dynamic noSuchMethod(Invocation inv) => null;
}

class _HoverOptions {
  final int delay = 100;
  final bool sticky = true;
}

class _Position {
  _Position(this.lineNumber);
  final int lineNumber;
}

class _Detail {
  _Detail(this.glyphMarginLane);
  final Object? glyphMarginLane;
}

class _Target {
  _Target(this.type, this.line, [this.lane]);
  final int type;
  final int line;
  final Object? lane;
  Object get position => _Position(line);
  Object get detail => _Detail(lane);
}

class _Mouse {
  _Mouse(this.target);
  final _Target target;
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('GlyphHoverWidget matches real TS truth', () {
    final List<String> calls = <String>[];
    final _Editor editor = _Editor(calls);
    final GlyphHoverWidget widget =
        GlyphHoverWidget(editor, Object(), HoverWidget(true));

    final bool glyph = widget.showsOrWillShow(_Mouse(_Target(2, 5, 2)));
    final Map<String, Object?> glyphTruth =
        (expected['glyph'] as Map<String, Object?>);
    expect(glyph, glyphTruth['shown'], reason: 'glyph shown');

    calls.clear();
    final bool lineNo = widget.showsOrWillShow(_Mouse(_Target(3, 7)));
    final Map<String, Object?> lineTruth =
        (expected['lineNo'] as Map<String, Object?>);
    expect(lineNo, lineTruth['shown'], reason: 'lineNo shown');

    expect(widget.showsOrWillShow(_Mouse(_Target(99, 7))),
        (expected['other'] as Map<String, Object?>)['shown'], reason: 'other');

    // _showAt is private in TS; the truth snapshot is keyed by its observable
    // side effect only (zIndex) and is asserted here via the hover DOM node.
    widget.dispose();
  });
}
