// 1:1 replay of resizableContentWidget.ts.
// Truth: tool/ts2dart/_batch509_truth.cjs -> batch509_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/browser/dom.dart' as dom
    show DomElement, DomRect, document, windowCarrier;
import '../lib/src/monaco/base/browser/window.dart' show mainWindow;
import '../lib/src/monaco/editor/common/core/position.dart' show Position;
import '../lib/src/monaco/editor/common/config/editor_options.dart'
    show IEditorHoverOptions;
import '../lib/src/monaco/editor/contrib/hover/browser/resizable_content_widget.dart'
    show ResizableContentWidget;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch509_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _MouseBox {
  _MouseBox(this.top, this.height);
  final int top;
  final int height;
}

class _Editor {
  _Editor(this.domNode, this.above);
  final dom.DomElement domNode;
  final bool above;

  dom.DomElement getDomNode() => domNode;
  _MouseBox getScrolledVisiblePosition(Object position) => _MouseBox(50, 20);
  Object getOption(int option) => IEditorHoverOptions(above: above);
}

class _Widget extends ResizableContentWidget {
  _Widget(Object editor) : super(editor);
  @override
  String getId() => 'test';
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  dom.windowCarrier(mainWindow).document.body.clientHeight = 600;
  final dom.DomElement editorDomNode = dom.document.createElement('div');
  editorDomNode.rect = dom.DomRect(top: 100, left: 0, width: 800, height: 600);
  final Object editor = _Editor(editorDomNode, true);
  final _Widget widget = _Widget(editor);

  test('ResizableContentWidget matches real TS truth', () {
    expect(<Object?>[
      widget.layoutCalls.map((List<Object?> c) => c).toList(),
      widget.sashes,
      widget.resizableNode.domNode.style['position'],
    ], <Object?>[
      (expected['initial'] as Map<String, dynamic>)['layouts'],
      (expected['initial'] as Map<String, dynamic>)['sashes'],
      (expected['initial'] as Map<String, dynamic>)['position'],
    ], reason: 'initial');

    expect(widget.findPositionPreference(100, Position(2, 3)), expected['above'],
        reason: 'above');
    expect(widget.sashes, expected['aboveSashes'],
        reason: 'aboveSashes');
    expect(widget.findPositionPreference(300, Position(2, 3)), expected['below'],
        reason: 'below');
    expect(widget.sashes, expected['belowSashes'],
        reason: 'belowSashes');
    expect(widget.availableVerticalSpaceAbove(Position(2, 3)), expected['spaceAbove'],
        reason: 'spaceAbove');
    expect(widget.availableVerticalSpaceBelow(Position(2, 3)), expected['spaceBelow'],
        reason: 'spaceBelow');
    expect(widget.isResizing, false);

    final _Widget noAbove = _Widget(_Editor(editorDomNode, false));
    expect(noAbove.findPositionPreference(100, Position(2, 3)), expected['noHoverAbove'],
        reason: 'noHoverAbove');
    noAbove.dispose();
    widget.dispose();
  });
}

