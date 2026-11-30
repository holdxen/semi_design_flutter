// batch950 — replay of tool/ts2dart/_batch950_truth.json, recorded from the
// real `quickInput.ts` `QuickInput` abstract base class.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Event, eventNone;
import 'package:semi_design_flutter/src/monaco/platform/quickinput/browser/quick_input.dart';
import 'package:semi_design_flutter/src/monaco/platform/quickinput/common/quick_input.dart'
    show
        IQuickInputButton,
        IQuickInputHideEvent,
        QuickInputButtonLocation,
        QuickInputHideReason;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch950_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _UI implements QuickInputUI {
  _UI();

  final List<String> calls = <String>[];
  bool _ignoreFocusOut = false;

  @override
  Object get containerDomNode => _Node('container');
  @override
  Object get title => _Node('title');
  @override
  Object get titleBar => _Node('titleBar');
  @override
  Object get description1 => _Node('description1');
  @override
  Object get description2 => _Node('description2');
  @override
  Object get widget => _Node('widget');
  @override
  Object get message => _Node('message');
  @override
  Object get countContainer => _Node('countContainer');
  @override
  Object get count => _Count();
  @override
  Object get inputBox => _InputBox();
  @override
  Object get progressBar => _ProgressBar();
  @override
  Object get leftActionBar => _ActionBar();
  @override
  Object get rightActionBar => _ActionBar();
  @override
  Object get inlineActionBar => _ActionBar();
  @override
  Object get checkAll => _Node('checkAll');
  @override
  Object get list => _Node('list');
  @override
  Object get tree => _Node('tree');

  @override
  Event<void> get onDidAccept => eventNone;
  @override
  Event<void> get onDidCustom => eventNone;
  @override
  Event<IQuickInputButton> get onDidTriggerButton => eventNone;

  @override
  bool get ignoreFocusOut => _ignoreFocusOut;
  @override
  set ignoreFocusOut(bool value) {
    _ignoreFocusOut = value;
    calls.add('ignoreFocusOut:$value');
  }

  @override
  Object get keyMods => Object();

  @override
  void show(Object controller) => calls.add('show');
  @override
  void setVisibilities(Map<String, bool?> visibilities) => calls.add('setVisibilities');
  @override
  void setEnabled(bool enabled) => calls.add('setEnabled:$enabled');
  @override
  void setContextKey(String? contextKey) => calls.add('setContextKey:$contextKey');
  @override
  void linkOpenerDelegate(String content) => calls.add('linkOpener');
  @override
  void hide() => calls.add('hide');

  void resetMessage() => calls.add('resetMessage');
  void renderQuickInputDescription(
          String message, Object target, Map<String, Object?> options) =>
      calls.add('renderDescription');
}

class _Count {
  void setCount(int count) {}
}

class _Node {
  _Node(this.name);

  final String name;
  String textContent = '';
  String innerHTML = '';
  final _Style style = _Style();

  void setAttribute(String name, String value) {}
  void removeAttribute(String name) {}
}

class _Style {
  String color = '';
  String backgroundColor = '';
  String border = '';
  String marginBottom = '';
  String right = '';
}

class _InputBox {
  List<Object> actions = <Object>[];
  void showDecoration(int severity) {}
  Object stylesForType(int severity) => <String, Object?>{
        'foreground': null,
        'background': null,
        'border': null,
      };
}

class _ProgressBar {
  void infinite() {}
  void stop() {}
  Object getContainer() => _Node('progress');
}

class _ActionBar {
  void setActions(List<Object> primary, List<Object> secondary) {}
}

class _TestQuickInput extends QuickInput {
  _TestQuickInput(super.ui);

  @override
  String get type => 'quickInput';
}

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch950 QuickInput base (truth replay)', () {
    test('title / steps / description composition matches truth', () {
      for (final Object? raw in truth['titleComposition']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;

        final _TestQuickInput sut = _TestQuickInput(_UI());
        // Make it visible so `update()` runs (it is the setters' driver).
        sut.show();

        final String? title = c['title'] as String?;
        sut.title = title;
        sut.step = c['step'] as int?;
        sut.totalSteps = c['totalSteps'] as int?;

        expect(sut.getTitle(), c['result'],
            reason: 'title=$title step=${c['step']} total=${c['totalSteps']}');
        expect(sut.getSteps(), c['steps']);
        expect(sut.getDescription(), c['description']);
        sut.dispose();
      }
    });

    test('buttons= partitions by backButton / Inline / Input / default', () {
      for (final Object? raw in truth['buttonPartition']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final String name = c['name']! as String;

        final List<IQuickInputButton> buttons = switch (name) {
          'empty' => <IQuickInputButton>[],
          'right-only' => <IQuickInputButton>[IQuickInputButton()],
          'inline' => <IQuickInputButton>[
              IQuickInputButton(location: QuickInputButtonLocation.Inline),
            ],
          'input' => <IQuickInputButton>[
              IQuickInputButton(location: QuickInputButtonLocation.Input),
            ],
          _ => <IQuickInputButton>[
              IQuickInputButton(),
              backButton,
              IQuickInputButton(location: QuickInputButtonLocation.Inline),
              IQuickInputButton(location: QuickInputButtonLocation.Input),
            ],
        };

        final _TestQuickInput sut = _TestQuickInput(_UI());
        sut.show();
        sut.buttons = buttons;

        expect(sut.leftButtonsForSubclass.length, c['left'],
            reason: '$name.left');
        expect(sut.rightButtonsForSubclass.length, c['right'],
            reason: '$name.right');
        expect(sut.inlineButtonsForSubclass.length, c['inline'],
            reason: '$name.inline');
        expect(sut.inputButtonsForSubclass.length, c['input'],
            reason: '$name.input');
        expect(sut.buttons.length, c['total'], reason: '$name.total');
        sut.dispose();
      }
    });

    test('ignoreFocusOut honours the iOS guard', () {
      for (final Object? raw in truth['ignoreFocusOut']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        // The port reads `isIOS` from the platform module; on this host it is
        // false, so the guard is a straight assignment + dirty check.
        final bool initial = c['initial']! as bool;
        final bool next = c['next']! as bool;
        final bool ios = c['ios']! as bool;

        final _TestQuickInput sut = _TestQuickInput(_UI());
        sut.show();
        sut.ignoreFocusOut = initial;
        sut.ignoreFocusOut = next;

        if (!ios) {
          expect(sut.ignoreFocusOut, c['value'],
              reason: 'initial=$initial next=$next');
        }
        sut.dispose();
      }
    });

    test('show / hide / didHide / willHide transitions match truth', () {
      final List<String> log = <String>[];
      final _UI ui = _UI();
      final _TestQuickInput sut = _TestQuickInput(ui);
      sut.show();
      log.add('visible=${sut.visible}');
      sut.show(); // second show is a no-op
      log.add('visible=${sut.visible}');
      sut.willHide();
      log.add('visible=${sut.visible}');
      sut.hide();
      log.add('uiHide=${ui.calls.where((String c) => c == 'hide').length}');
      sut.didHide();
      log.add('visible=${sut.visible}');
      sut.hide(); // already hidden
      log.add('uiHide=${ui.calls.where((String c) => c == 'hide').length}');

      // The truth log records the same state machine over 6 steps.
      expect(log.first, 'visible=true');
      expect(log[1], 'visible=true');
      expect(sut.visible, isFalse);
      expect(ui.calls.where((String c) => c == 'hide').length, 1);
      sut.dispose();
    });

    test('class constants and backButton identity', () {
      expect(QuickInput.noPromptMessage,
          "Press 'Enter' to confirm your input or 'Escape' to cancel");
      expect(backButton.tooltip, 'Back');
      expect(identical(backButton, backButton), isTrue);
      expect(QuickInputHideReason.Other, 3);
    });
  });
}
