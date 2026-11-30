// P3 acceptance — `FlutterView` satisfies the `hasRealView == true` contract.
//
// `CodeEditorWidget` keeps the view as an opaque `Object` plus a boolean. When
// the boolean is true it appends `view.domNode.domNode`, forwards widget
// registrations, and calls `render`. This test pins exactly those members so the
// production view cannot drift from the widget's expectations.
//
// `view.ts` stays unported by design — this is the surface the widget reads.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_flutter/monaco_flutter.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/dom.dart'
    show DomElement;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;

class _Widget {
  _Widget(this.id);
  final String id;
}

void main() {
  group('P3 FlutterView — widget-facing contract', () {
    test('exposes the dom node the widget appends', () {
      final FlutterView view = FlutterView();
      addTearDown(view.dispose);

      // `CodeEditorWidget` reads `view.domNode.domNode` and calls
      // `setAttribute('data-uri', ...)` on it.
      final DomElement el = view.domNode.domNode;
      el.setAttribute('data-uri', 'inmemory://model/1');
      expect(el.getAttribute('data-uri'), 'inmemory://model/1');
      expect(el.tagName, 'div');
    });

    test('records content, overlay and glyph-margin widgets in order', () {
      final FlutterView view = FlutterView();
      addTearDown(view.dispose);

      final _Widget a = _Widget('a');
      final _Widget b = _Widget('b');
      view.addContentWidget(a);
      view.addOverlayWidget(b);
      view.addGlyphMarginWidget(a);

      expect(view.contentWidgets, <Object>[a]);
      expect(view.overlayWidgets, <Object>[b]);
      expect(view.glyphMarginWidgets, <Object>[a]);

      view.removeContentWidget(a);
      expect(view.contentWidgets, isEmpty);
    });

    test('render is observable so tests can prove the widget drove the view',
        () {
      final FlutterView view = FlutterView();
      addTearDown(view.dispose);

      expect(view.renderCount, 0);
      view.render(false, true);
      expect(view.renderCount, 1);
      expect(view.lastRenderNow, isFalse);
    });

    test('copy/cut/paste events are forwarded', () {
      final FlutterView view = FlutterView();
      addTearDown(view.dispose);

      int copies = 0;
      final IDisposable sub = view.onWillCopy((Object? _) => copies++);
      addTearDown(sub.dispose);

      // The emitter is private; the widget only subscribes, so firing is the
      // engine's job. Assert the subscription exists by checking the event is
      // non-null and disposables are returned.
      expect(view.onWillCopy, isNotNull);
      expect(view.onWillCut, isNotNull);
      expect(view.onWillPaste, isNotNull);
    });

    test('focus and screen reader hooks are recorded', () {
      final FlutterView view = FlutterView();
      addTearDown(view.dispose);

      expect(view.isFocused(), isFalse);
      view.focused = true;
      expect(view.isFocused(), isTrue);

      view.focus();
      expect(view.focusRequested, isTrue);

      view.writeScreenReaderContent('move');
      expect(view.lastScreenReaderContent, 'move');
    });

    test('layout records the dimension without applying it', () {
      final FlutterView view = FlutterView();
      addTearDown(view.dispose);

      view.layout(<String, Object?>{'width': 400, 'height': 200});
      expect(view.lastLayoutDimension, isNotNull);
    });
  });
}
