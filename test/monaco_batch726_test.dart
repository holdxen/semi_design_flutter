// 1:1 replay of pointerHandler.ts handler selection and gestures.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/controller/pointer_handler.dart'
    as pointer;

final Map<String, Object?> _truth =
    jsonDecode(File('tool/ts2dart/batch726_truth.json').readAsStringSync())
        as Map<String, Object?>;

Object? _norm(Object? value) {
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map((k, v) => MapEntry<String, Object?>('$k', _norm(v)));
  }
  if (value is num) return value.toDouble();
  return value;
}

class _Position {
  const _Position(this.lineNumber, this.column);

  final int lineNumber;
  final int column;

  @override
  String toString() => '[object Object]';
}

class _DomNode {
  bool contains(Object target) => true;
}

class _ViewHelper {
  final _DomNode linesContentDomNode = _DomNode();
  final Object viewDomNode = Object();
  final List<String> calls = <String>[];

  void focusTextArea() => calls.add('focusTextArea');
  void dispatchTextAreaEvent(Object event) =>
      calls.add('dispatchTextAreaEvent:${(event as Map)['type']}');
}

class _ViewController {
  final List<Object?> calls = <List<Object?>>[];

  void dispatchMouse(Object payload) =>
      calls.add(<Object?>['dispatchMouse', jsonEncode(payload)]);

  void moveTo(Object position, int revealType) =>
      calls.add(<Object?>['moveTo', '$position', revealType]);
}

class _ViewLayout {
  final List<List<Object?>> calls = <List<Object?>>[];

  void deltaScrollNow(num x, num y) => calls.add(<Object?>[x, y]);
}

class _ViewModel {
  _ViewModel(this.viewLayout);

  final _ViewLayout viewLayout;
}

class _ViewContext {
  final _ViewLayout viewLayout = _ViewLayout();

  _ViewModel get viewModel => _ViewModel(viewLayout);
}

class _Target {
  _Target(this.position, [this.injectedText = false]);

  final Object position;
  final bool injectedText;
  final int type = pointer.mouseTargetTypeContentText;
  final Map<String, Object?> detail = <String, Object?>{};

  Map<String, Object?> toTruthTarget() => <String, Object?>{
    'position': position,
    'type': type,
    'detail': <String, Object?>{'injectedText': injectedText ? <String, Object?>{} : null},
  };
}

Map<String, Object?> _mapPosition(int line, int column) =>
    <String, Object?>{'lineNumber': line, 'column': column};

void main() {
  final Map<String, Object?> expected = <String, Object?>{};
  for (final Object? raw in (_truth['cases'] as List<Object?>)) {
    final List<Object?> entry = raw as List<Object?>;
    expected[entry[0] as String] = entry[1];
  }
  final Map<String, List<List<Object?>>> actual =
      <String, List<List<Object?>>>{};

  void record(String name, List<Object?> asserts) {
    actual[name] = asserts.map((Object? a) => (a as List<Object?>).toList()).toList();
  }

  final List<List<Object?>> listeners = <List<Object?>>[];
  final List<Object?> targets = <Object?>[];
  final _ViewContext viewContext = _ViewContext();
  final _ViewController viewController = _ViewController();
  final _ViewHelper viewHelper = _ViewHelper();

  pointer.pointerHandlerAddGestureTarget = (Object node) => Object();
  pointer.pointerHandlerAddListener = (
    Object node,
    String type,
    void Function(Object event) listener,
  ) {
    listeners.add(<Object?>[type, listener]);
    return Object();
  };
  pointer.pointerHandlerCreateEvent = (String kind) =>
      <String, Object?>{'type': ''};
  pointer.pointerHandlerCreateMouseTarget = (pointer.PointerEditorMouseEvent e) {
    if (targets.isEmpty) {
      return <String, Object?>{
        'position': null,
        'type': pointer.mouseTargetTypeContentText,
        'detail': <String, Object?>{'injectedText': null},
      };
    }
    return targets.removeAt(0);
  };

  void reset() {
    listeners.clear();
    targets.clear();
    viewController.calls.clear();
    viewHelper.calls.clear();
    viewContext.viewLayout.calls.clear();
    pointer.pointerHandlerIsIOS = false;
    pointer.pointerHandlerIsAndroid = false;
    pointer.pointerHandlerIsMobile = false;
    pointer.mainWindowTouchEvent = false;
    pointer.browserFeaturesPointerEvents = true;
  }

  void Function(Object event) listener(String type) =>
      listeners.firstWhere((List<Object?> l) => l[0] == type)[1] as void Function(Object);

  String handlerName(pointer.PointerHandler h) {
    if (h.handler is pointer.PointerEventHandler) return 'PointerEventHandler';
    if (h.handler is pointer.TouchHandler) return 'TouchHandler';
    return 'MouseHandler';
  }

  test('handler selection', () {
    final List<bool> combos = <bool>[
      false, false, false, false, true,
      true, false, false, true, false,
      false, true, true, true, false,
      false, false, false, true, true,
    ];
    final List<String> names = <String>[];
    for (int i = 0; i < combos.length; i += 5) {
      reset();
      pointer.pointerHandlerIsIOS = combos[i];
      pointer.pointerHandlerIsAndroid = combos[i + 1];
      pointer.pointerHandlerIsMobile = combos[i + 2];
      pointer.mainWindowTouchEvent = combos[i + 3];
      pointer.browserFeaturesPointerEvents = combos[i + 4];
      names.add(handlerName(pointer.PointerHandler(
          viewContext, viewController, viewHelper)));
    }
    record('handlerSelection', <Object?>[
      <Object?>['vals', jsonEncode(names)],
    ]);
  });

  test('pointer type changes and gestures', () {
    reset();
    pointer.pointerHandlerIsIOS = true;
    final pointer.PointerHandler h = pointer.PointerHandler(
        viewContext, viewController, viewHelper);
    final void Function(Object) pointerDown = listener('pointerdown');
    final void Function(Object) change = listener('change');
    pointerDown(<String, Object?>{'pointerType': 'mouse'});
    change(<String, Object?>{
      'translationX': 1,
      'translationY': 2,
      'tapCount': 1,
      'preventDefault': () {},
    });
    pointerDown(<String, Object?>{'pointerType': 'touch'});
    change(<String, Object?>{
      'translationX': 3,
      'translationY': 4,
      'tapCount': 1,
      'preventDefault': () {},
    });
    pointerDown(<String, Object?>{'pointerType': 'pen'});
    targets.add(_Target(_mapPosition(2, 3), true).toTruthTarget());
    change(<String, Object?>{
      'translationX': 5,
      'translationY': 6,
      'tapCount': 2,
      'preventDefault': () {},
    });
    record('pointerEvents', <Object?>[
      <Object?>[
        'json',
        jsonEncode(<Object?>[
          viewContext.viewLayout.calls,
          viewController.calls,
          h.handler.calls,
        ]),
      ],
    ]);
  });

  test('pointer tap dispatch', () {
    reset();
    pointer.pointerHandlerIsIOS = true;
    pointer.PointerHandler(viewContext, viewController, viewHelper);
    final void Function(Object) tap = listener('tap');
    tap(<String, Object?>{'initialTarget': null, 'preventDefault': () {}});
    targets.add(_Target(_mapPosition(4, 5)).toTruthTarget());
    targets.add(_Target(_mapPosition(6, 7), true).toTruthTarget());
    tap(<String, Object?>{
      'initialTarget': Object(),
      'tapCount': 1,
      'preventDefault': () {},
    });
    tap(<String, Object?>{
      'initialTarget': Object(),
      'tapCount': 2,
      'preventDefault': () {},
    });
    record('pointerTap', <Object?>[
      <Object?>['json', jsonEncode(<Object?>[viewController.calls, viewHelper.calls])],
    ]);
  });

  test('touch handler tap and change', () {
    reset();
    pointer.mainWindowTouchEvent = true;
    final pointer.PointerHandler h = pointer.PointerHandler(
        viewContext, viewController, viewHelper);
    targets.add(_Target(const _Position(9, 2)).toTruthTarget());
    listener('tap')(<String, Object?>{'preventDefault': () {}});
    listener('change')(<String, Object?>{'translationX': 7, 'translationY': 8});
    record('touchHandler', <Object?>[
      <Object?>[
        'json',
        jsonEncode(<Object?>[
          viewController.calls,
          viewHelper.calls,
          viewContext.viewLayout.calls,
        ]),
      ],
      <Object?>['val', handlerName(h)],
    ]);
  });

  test('touch pointer-down is ignored', () {
    reset();
    pointer.pointerHandlerIsIOS = true;
    final pointer.PointerHandler h = pointer.PointerHandler(
        viewContext, viewController, viewHelper);
    final pointer.PointerEventHandler handler = h.handler as pointer.PointerEventHandler;
    handler.pointerEventFactory.onPointerDownCallback!(
      pointer.PointerEditorMouseEvent(
          <String, Object?>{'pointerType': 'touch'}, false, Object()),
      1,
    );
    handler.pointerEventFactory.onPointerDownCallback!(
      pointer.PointerEditorMouseEvent(
          <String, Object?>{'pointerType': 'pen'}, false, Object()),
      2,
    );
    record('mouseDownTouchIgnored', <Object?>[
      <Object?>['json', jsonEncode(h.handler.calls)],
    ]);
  });

  test('getTargetAtClientPoint', () {
    reset();
    final pointer.PointerHandler h = pointer.PointerHandler(
        viewContext, viewController, viewHelper);
    record('getTarget', <Object?>[
      <Object?>['json', jsonEncode(h.getTargetAtClientPoint(10, 20))],
    ]);
  });

  test('all cases match TS truth', () {
    expect(actual.keys.length, equals(expected.length));
    for (final MapEntry<String, Object?> entry in expected.entries) {
      final List<Object?> ts =
          ((entry.value as Map<String, Object?>)['asserts'] as List<Object?>);
      final List<Object?> dartAsserts = actual[entry.key]!;
      expect(dartAsserts.length, equals(ts.length), reason: entry.key);
      for (int i = 0; i < ts.length; i++) {
        final List<Object?> t = ts[i] as List<Object?>;
        final List<Object?> d = dartAsserts[i] as List<Object?>;
        expect(d[0], equals(t[0]), reason: '${entry.key}#$i kind');
        if (t[0] == 'json' || t[0] == 'vals') {
          expect(_norm(jsonDecode(d[1] as String)),
              equals(_norm(jsonDecode(t[1] as String))),
              reason: '${entry.key}#$i payload');
        } else {
          expect('${d[1]}', equals('${t[1]}'), reason: '${entry.key}#$i value');
        }
      }
    }
  });
}
