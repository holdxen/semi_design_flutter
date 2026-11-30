// 1:1 replay of glyphHoverController.ts.
// Truth: tool/ts2dart/_batch535_truth.cjs -> batch535_truth.json.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import '../lib/src/monaco/base/common/event.dart' show Emitter;
import '../lib/src/monaco/editor/common/config/editor_options.dart' show EditorOption;
import '../lib/src/monaco/editor/contrib/hover/browser/hover_utils.dart'
    show HoverMouseFlags, IEditorMouseEventForHover;
import '../lib/src/monaco/editor/contrib/hover/browser/glyph_hover_controller.dart'
    show GlyphHoverController;

Map<String, dynamic> _truth() =>
    (jsonDecode(File('tool/ts2dart/batch535_truth.json').readAsStringSync())
        as Map<String, dynamic>);

class _HoverOptions {
  final String enabled = 'on';
  final bool sticky = false;
  final int hidingDelay = 100;
}

class _Events {
  final Emitter<Object> down = Emitter<Object>();
  final Emitter<Object> up = Emitter<Object>();
  final Emitter<Object> move = Emitter<Object>();
  final Emitter<Object> leave = Emitter<Object>();
  final Emitter<Object> key = Emitter<Object>();
  final Emitter<Object> config = Emitter<Object>();
  final Emitter<Object> model = Emitter<Object>();
  final Emitter<Object> content = Emitter<Object>();
  final Emitter<Object> scroll = Emitter<Object>();
}

class _Editor {
  _Editor(this.events);
  final _Events events;
  Object? getContribution(String id) => controller;
  GlyphHoverController? controller;
  bool hasModel() => true;
  Object getOption(int id) => id == EditorOption.hover ? _HoverOptions() : 'altKey';
  Object get onMouseDown => events.down.event;
  Object get onMouseUp => events.up.event;
  Object get onMouseMove => events.move.event;
  Object get onMouseLeave => events.leave.event;
  Object get onKeyDown => events.key.event;
  Object get onDidChangeConfiguration => events.config.event;
  Object get onDidChangeModel => events.model.event;
  Object get onDidChangeModelContent => events.content.event;
  Object get onDidScrollChange => events.scroll.event;
}

class _Widget {
  _Widget(this.calls);
  final List<String> calls;
  bool showsOrWillShow(Object e) {
    calls.add('shows');
    return true;
  }

  void hide() => calls.add('hideWidget');
  Object? getDomNode() => null;
  void dispose() {}
}

class _Inst {
  _Inst(this.calls);
  final List<String> calls;
  Object createInstance(Object type, Object editor) => _Widget(calls);
}

class _Scroll {
  final bool scrollTopChanged = true;
  final bool scrollLeftChanged = false;
}

class _KeyEvent {
  final int keyCode = 1;
}

class _Mouse implements IEditorMouseEventForHover {
  @override
  HoverMouseFlags get event => HoverMouseFlags();
}

void main() {
  final Map<String, dynamic> truth = _truth();
  final Map<String, Object?> expected = <String, Object?>{
    for (final dynamic raw in (truth['cases'] as List<dynamic>))
      raw[0] as String: raw[1],
  };

  test('GlyphHoverController matches real TS truth', () {
    final List<String> calls = <String>[];
    final _Editor editor = _Editor(_Events());
    final GlyphHoverController controller =
        GlyphHoverController(editor, _Inst(calls));
    editor.controller = controller;
    final Object mouse = _Mouse();

    editor.events.move.fire(mouse);
    Object? strip(Object? v) => v is List<dynamic>
        ? v.where((dynamic e) => e != 'cancelScheduler').toList()
        : v;
    expect(calls, strip(expected['mouseMove']), reason: 'mouseMove');
    editor.events.leave.fire(mouse);
    expect(calls, strip(expected['leave']), reason: 'leave');
    editor.events.down.fire(mouse);
    editor.events.up.fire(mouse);
    expect(calls, strip(expected['downUp']), reason: 'downUp');
    editor.events.scroll.fire(_Scroll());
    expect(calls, strip(expected['scroll']), reason: 'scroll');
    editor.events.key.fire(_KeyEvent());
    expect(calls, strip(expected['key']), reason: 'key');
    controller.dispose();
  });
}
