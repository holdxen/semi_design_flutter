// batch947 — replay of tool/ts2dart/_batch947_truth.json.
//
// The truth file is extracted **verbatim from the upstream test suite**
// (`editor/test/browser/controller/textAreaInput.test.ts`): 19 real browser IME
// recordings (macOS/Windows/Windows 11/Linux × Chrome/Firefox/Safari, 546 DOM
// events total) together with the exact outgoing-event sequences the upstream
// tests assert.
//
// The Dart side re-runs every recording through the **real ported**
// `TextAreaInput` and compares both the emitted events and the resulting text /
// selection state.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/browser/keyboard_event.dart'
    show KeyboardEvent;
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Emitter, Event, eventNone;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show Disposable, DisposableStore;
import 'package:semi_design_flutter/src/monaco/base/common/platform.dart'
    show OperatingSystem;
import 'package:semi_design_flutter/src/monaco/editor/browser/controller/edit_context/text_area/text_area_edit_context_input.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/controller/edit_context/text_area/text_area_edit_context_state.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/view_model/view_context.dart'
    show ViewContext;
import 'package:semi_design_flutter/src/monaco/platform/accessibility/test/common/test_accessibility_service.dart'
    show TestAccessibilityService;
import 'package:semi_design_flutter/src/monaco/platform/log/common/log.dart'
    show NullLogService;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch947_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

/// 1:1: `OutgoingType | OutgoingCompositionStart | OutgoingCompositionUpdate |
/// OutgoingCompositionEnd` — compared as maps so `deepStrictEqual` ordering
/// matches the upstream expectations.
typedef _OutgoingEvent = Map<String, Object?>;

Future<void> _yieldNow() => Future<void>.microtask(() {});

/// 1:1: the `CompositionEvent` members the port reads.
class _CompositionEventLike {
  _CompositionEventLike(this.data);

  final String? data;
}

/// 1:1: the `InputEvent` members the port reads.
class _InputEventLike {
  _InputEventLike(this.data, this.inputType, this.isComposing);

  final String? data;
  final String? inputType;
  final bool? isComposing;
}

class _FakeHost implements ITextAreaInputHost {
  @override
  ViewContext get context => throw UnimplementedError();

  @override
  TextAreaState getScreenReaderContent() =>
      TextAreaState('', 0, 0, null, null);

  @override
  Position deduceModelPosition(
          Position viewAnchorPosition, int deltaOffset, int lineFeedCnt) =>
      throw StateError('Function not implemented.');
}

/// 1:1: the upstream test's `ICompleteTextAreaWrapper` recording player.
class _RecordingWrapper extends Disposable implements ICompleteTextAreaWrapper {
  final Emitter<Object> _onKeyDown = Emitter<Object>();
  @override
  Event<Object> get onKeyDown => _onKeyDown.event;
  final Emitter<Object> _onKeyPress = Emitter<Object>();
  @override
  Event<Object> get onKeyPress => _onKeyPress.event;
  final Emitter<Object> _onKeyUp = Emitter<Object>();
  @override
  Event<Object> get onKeyUp => _onKeyUp.event;
  final Emitter<Object> _onCompositionStart = Emitter<Object>();
  @override
  Event<Object> get onCompositionStart => _onCompositionStart.event;
  final Emitter<Object> _onCompositionUpdate = Emitter<Object>();
  @override
  Event<Object> get onCompositionUpdate => _onCompositionUpdate.event;
  final Emitter<Object> _onCompositionEnd = Emitter<Object>();
  @override
  Event<Object> get onCompositionEnd => _onCompositionEnd.event;
  final Emitter<Object> _onBeforeInput = Emitter<Object>();
  @override
  Event<Object> get onBeforeInput => _onBeforeInput.event;
  final Emitter<Object> _onInput = Emitter<Object>();
  @override
  Event<Object> get onInput => _onInput.event;
  @override
  Event<Object> get onCut => eventNone;
  @override
  Event<Object> get onCopy => eventNone;
  @override
  Event<Object> get onPaste => eventNone;
  @override
  Event<Object> get onFocus => eventNone;
  @override
  Event<Object> get onBlur => eventNone;
  @override
  Event<void> get onSyntheticTap => eventNone;
  @override
  Object get ownerDocument => Object();

  String _value = '';
  int _selectionStart = 0;
  int _selectionEnd = 0;
  String _selectionDirection = 'none';
  Map<String, Object?>? _currDispatchingEvent;

  void initialize(Map<String, Object?> state) {
    _value = state['value']! as String;
    _selectionStart = state['selectionStart']! as int;
    _selectionEnd = state['selectionEnd']! as int;
  }

  void dispatchRecordedEvent(Map<String, Object?> event) {
    _currDispatchingEvent = event;
    final Map<String, Object?> state =
        event['state']! as Map<String, Object?>;
    _value = state['value']! as String;
    _selectionStart = state['selectionStart']! as int;
    _selectionEnd = state['selectionEnd']! as int;
    _selectionDirection = state['selectionDirection']! as String;

    final String type = event['type']! as String;
    if (type == 'keydown' || type == 'keypress' || type == 'keyup') {
      final KeyboardEvent mockEvent = KeyboardEvent(
        type: type,
        charCode: event['charCode']! as int,
        keyCode: event['keyCode']! as int,
        ctrlKey: event['ctrlKey']! as bool,
        shiftKey: event['shiftKey']! as bool,
        altKey: event['altKey']! as bool,
        metaKey: event['metaKey']! as bool,
        code: event['code']! as String,
        key: event['key']! as String,
        isComposing: event['isComposing']! as bool,
        getModifierState: (String keyArg) => false,
      );
      if (type == 'keydown') {
        _onKeyDown.fire(mockEvent);
      } else if (type == 'keypress') {
        _onKeyPress.fire(mockEvent);
      } else {
        _onKeyUp.fire(mockEvent);
      }
    } else if (type == 'compositionstart' ||
        type == 'compositionupdate' ||
        type == 'compositionend') {
      final _CompositionEventLike mockEvent =
          _CompositionEventLike(event['data'] as String?);
      if (type == 'compositionstart') {
        _onCompositionStart.fire(mockEvent);
      } else if (type == 'compositionupdate') {
        _onCompositionUpdate.fire(mockEvent);
      } else {
        _onCompositionEnd.fire(mockEvent);
      }
    } else if (type == 'beforeinput' || type == 'input') {
      final _InputEventLike mockEvent = _InputEventLike(
        event['data'] as String?,
        event['inputType'] as String?,
        event['isComposing'] as bool?,
      );
      if (type == 'beforeinput') {
        _onBeforeInput.fire(mockEvent);
      } else {
        _onInput.fire(mockEvent);
      }
    } else {
      throw StateError('Not Implemented');
    }
    _currDispatchingEvent = null;
  }

  @override
  String getValue() => _value;

  @override
  void setValue(String reason, String value) {
    if (_currDispatchingEvent?['type'] == 'compositionstart') {
      fail('should not change the state of the textarea in a compositionstart');
    }
    _value = value;
  }

  @override
  int getSelectionStart() =>
      _selectionDirection == 'backward' ? _selectionEnd : _selectionStart;

  @override
  int getSelectionEnd() =>
      _selectionDirection == 'backward' ? _selectionStart : _selectionEnd;

  @override
  void setSelectionRange(String reason, int selectionStart, int selectionEnd) {
    if (_currDispatchingEvent?['type'] == 'compositionstart') {
      fail('should not change the state of the textarea in a compositionstart');
    }
    _selectionStart = selectionStart;
    _selectionEnd = selectionEnd;
    _selectionDirection = selectionStart != selectionEnd ? 'forward' : 'none';
  }

  @override
  void setIgnoreSelectionChangeTime(String reason) {}

  @override
  int getIgnoreSelectionChangeTime() => 0;

  @override
  void resetSelectionChangeTime() {}

  @override
  bool hasFocus() => true;
}

/// 1:1: `simulateInteraction(recorded)`.
Future<List<_OutgoingEvent>> _simulateInteraction(
    Map<String, Object?> recorded) async {
  final DisposableStore disposables = DisposableStore();
  final _RecordingWrapper wrapper = disposables.add(_RecordingWrapper());
  final Map<String, Object?> env =
      recorded['env']! as Map<String, Object?>;
  final Map<String, Object?> browserEnv =
      env['browser']! as Map<String, Object?>;

  final TextAreaInput input = disposables.add(TextAreaInput(
    _FakeHost(),
    wrapper,
    env['OS']! as int,
    IBrowser(
      isAndroid: browserEnv['isAndroid']! as bool,
      isFirefox: browserEnv['isFirefox']! as bool,
      isChrome: browserEnv['isChrome']! as bool,
      isSafari: browserEnv['isSafari']! as bool,
    ),
    TestAccessibilityService(),
    NullLogService(),
  ));

  wrapper.initialize(recorded['initial']! as Map<String, Object?>);
  input.initializeFromTest();

  final List<_OutgoingEvent> outgoingEvents = <_OutgoingEvent>[];

  disposables.add(input.onType((ITypeData e) => outgoingEvents.add(
        <String, Object?>{
          'type': 'type',
          'text': e.text,
          'replacePrevCharCnt': e.replacePrevCharCnt,
          'replaceNextCharCnt': e.replaceNextCharCnt,
          'positionDelta': e.positionDelta,
        },
      )));
  disposables.add(input.onCompositionStart((ICompositionStartEvent e) =>
      outgoingEvents.add(<String, Object?>{
        'type': 'compositionStart',
        'data': e.data,
      })));
  disposables.add(input.onCompositionUpdate((ICompositionData e) =>
      outgoingEvents.add(<String, Object?>{
        'type': 'compositionUpdate',
        'data': e.data,
      })));
  disposables.add(input.onCompositionEnd((void e) =>
      outgoingEvents.add(<String, Object?>{'type': 'compositionEnd'})));

  for (final Object? raw in recorded['events']! as List<Object?>) {
    wrapper.dispatchRecordedEvent(raw as Map<String, Object?>);
    await _yieldNow();
  }

  disposables.dispose();

  return outgoingEvents;
}

/// 1:1: `interpretTypeEvents(OS, browser, initialState, events)`.
Map<String, Object?> _interpretTypeEvents(
  int os,
  Map<String, Object?> browser,
  Map<String, Object?> initialState,
  List<_OutgoingEvent> events,
) {
  String text = initialState['value']! as String;
  int selectionStart = initialState['selectionStart']! as int;
  int selectionEnd = initialState['selectionEnd']! as int;
  for (final _OutgoingEvent event in events) {
    if (event['type'] == 'type') {
      final int replacePrevCharCnt = event['replacePrevCharCnt']! as int;
      final int replaceNextCharCnt = event['replaceNextCharCnt']! as int;
      final String eventText = event['text']! as String;
      text = text.substring(0, selectionStart - replacePrevCharCnt) +
          eventText +
          text.substring(selectionEnd + replaceNextCharCnt);
      selectionStart = selectionStart - replacePrevCharCnt + eventText.length;
      selectionEnd = selectionStart;

      final int positionDelta = event['positionDelta']! as int;
      if (positionDelta != 0) {
        selectionStart += positionDelta;
        selectionEnd += positionDelta;
      }
    }
  }
  return <String, Object?>{
    'value': text,
    'selectionStart': selectionStart,
    'selectionEnd': selectionEnd,
    'selectionDirection': (browser['isFirefox']! as bool ||
            os == OperatingSystem.Windows ||
            os == OperatingSystem.Linux)
        ? 'forward'
        : 'none',
  };
}

void main() {
  // Loaded eagerly: the group body builds one `test()` per recording, which
  // runs during registration (before any setUpAll).
  final Map<String, Object?> truth = _loadTruth();

  group('batch947 TextAreaInput (real IME recordings)', () {
    final List<Object?> tests = truth['tests']! as List<Object?>;

    for (final Object? raw in tests) {
      final Map<String, Object?> t = raw as Map<String, Object?>;
      final String name = t['name']! as String;

      test(name, () async {
        final Map<String, Object?> recorded =
            t['recorded']! as Map<String, Object?>;

        final List<_OutgoingEvent> actualOutgoingEvents =
            await _simulateInteraction(recorded);
        expect(actualOutgoingEvents, t['expected'],
            reason: 'outgoing events');

        final Map<String, Object?> actualResultingState = _interpretTypeEvents(
          (recorded['env']! as Map<String, Object?>)['OS']! as int,
          (recorded['env']! as Map<String, Object?>)['browser']!
              as Map<String, Object?>,
          recorded['initial']! as Map<String, Object?>,
          actualOutgoingEvents,
        );
        expect(actualResultingState, recorded['final'], reason: 'final state');
      });
    }
  });
}
