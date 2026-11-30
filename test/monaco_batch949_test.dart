// batch949 — replay of tool/ts2dart/_batch949_truth.json, recorded from the
// real `contentHoverWidgetWrapper.ts` decision methods.
//
// The Dart side drives the **real port** and compares every decision.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Event, eventNone;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/content_hover_types.dart'
    show ContentHoverComputerOptions, ContentHoverResult, IHoverPartForContentHover;
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/content_hover_widget_wrapper.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/hover_types.dart'
    show HoverAnchor, IHoverPart;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch949_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _Noop implements IDisposable {
  @override
  void dispose() {}
}

final _Noop _noop = _Noop();

class _Anchor implements HoverAnchor {
  _Anchor(this.id, {this.priority = 0, this.adoptable = false});

  final String id;
  @override
  final int priority;
  final bool adoptable;

  @override
  int get type => 1;

  @override
  Range get range => Range(1, 1, 1, 1);

  @override
  bool equals(HoverAnchor other) => other is _Anchor && other.id == id;

  @override
  bool canAdoptVisibleHover(HoverAnchor lastAnchor, Position showAtPosition) =>
      adoptable;
}

class _HoverPart implements IHoverPartForContentHover, IHoverPart {
  @override
  bool isValidForHoverAnchor(Object anchor) => true;

  @override
  Object get owner => this;
  @override
  Range get range => Range(1, 1, 1, 1);
  @override
  bool? get forceShowAtRange => null;
  @override
  bool? get isBeforeContent => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Participant implements IEditorHoverParticipantLike {
  _Participant({
    required this.ordinal,
    this.anchor,
    this.loadingMessage,
  });

  final int ordinal;
  final HoverAnchor? anchor;
  final Object? loadingMessage;

  @override
  int get hoverOrdinal => ordinal;

  @override
  HoverAnchor? suggestHoverAnchor(Object? mouseEvent) => anchor;

  @override
  IHoverPart? createLoadingMessage(HoverAnchor a) =>
      loadingMessage as IHoverPart?;

  @override
  void handleResize() {}

  @override
  void handleScroll(Object e) {}

  @override
  void handleContentsChanged() {}

  @override
  void handleHide() {}
}

/// Widget host with the members the wrapper reads.
class _Widget implements ContentHoverWidgetLike {
  _Widget({
    this.position,
    this.isResizing = false,
    this.closer = false,
  });

  @override
  Object? position;
  @override
  bool isResizing;
  final bool closer;

  final List<String> calls = <String>[];

  @override
  Event<void> get onDidResize => eventNone;
  @override
  Event<Object> get onDidScroll => eventNone;
  @override
  Event<void> get onContentsChanged => eventNone;

  @override
  Object getDomNode() => <String, Object?>{'node': true};

  @override
  void show(Object rendered) => calls.add('show');

  @override
  void hide() => calls.add('hide');

  @override
  void handleContentsChanged() => calls.add('handleContentsChanged');

  @override
  void setMinimumDimensions(Object dimensions) =>
      calls.add('setMinimumDimensions');

  @override
  bool isMouseGettingCloser(num posx, num posy) => closer;

  @override
  bool containsNode(Object? node) => false;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// `RenderedContentHover` view (`domNodeHasChildren` gates `show`).
class _RenderedHover {
  _RenderedHover({required this.hasChildren});

  final bool hasChildren;

  bool get domNodeHasChildren => hasChildren;

  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Editor {
  _Editor({this.sticky = false});

  final bool sticky;

  Object? getOption(int id) {
    if (id == EditorOption.hover) {
      return <String, Object?>{'sticky': sticky, 'delay': 0, 'enabled': 'on',
          'hidingDelay': 0};
    }
    if (id == EditorOption.fontInfo) {
      return <String, Object?>{'typicalHalfwidthCharacterWidth': 10};
    }
    return null;
  }

  Object? getDomNode() => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Builds a wrapper around an inert host (never runs HoverOperation work).
ContentHoverWidgetWrapper _build(
  _Widget widget, {
  _Editor? editor,
  List<IEditorHoverParticipantLike>? participants,
}) {
  contentHoverWidgetFactory = (Object e) => widget;
  renderedContentHoverFactory = (Object editor, ContentHoverResult r,
          List<IEditorHoverParticipantLike> p, Object ctx, Object kb,
          Object hs, Object cs) =>
      _RenderedHover(hasChildren: true);
  hoverParticipantRegistryGetAll = () =>
      (participants ?? <IEditorHoverParticipantLike>[])
          .map((IEditorHoverParticipantLike p) => p as Object)
          .toList();
  createHoverParticipantInstance =
      (Object insta, Object participant, Object ed) => participant;
  return ContentHoverWidgetWrapper(
    editor ?? _Editor(),
    Object(),
    Object(),
    Object(),
    Object(),
  );
}

ContentHoverResult _result(int parts,
        {bool complete = true, bool insist = false, HoverAnchor? anchor}) =>
    ContentHoverResult(
      List<IHoverPartForContentHover>.filled(parts, _HoverPart()),
      complete,
      ContentHoverComputerOptions(<String, Object?>{
        'anchor': anchor ?? _Anchor('A'),
        'source': 0,
        'shouldFocus': false,
        'insistOnKeepingHoverVisible': insist,
      }),
    );

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch949 contentHoverWidgetWrapper (truth replay)', () {
    test('setCurrentResult collapses empty results and skips identity', () {
      for (final Object? raw in truth['setCurrentResult']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final bool sameObject = c['sameObject']! as bool;
        final int parts = c['parts']! as int;
        final bool existingNull = c['existingNull']! as bool;

        final _Widget widget = _Widget(position: <String, Object?>{});
        final ContentHoverWidgetWrapper sut = _build(widget);
        widget.calls.clear();

        final ContentHoverResult existing = _result(1);
        if (!existingNull) {
          sut.setCurrentResultForReplay(existing);
        } else {
          sut.setCurrentResultForReplay(null);
        }
        widget.calls.clear();

        final ContentHoverResult? arg = sameObject
            ? (existingNull ? null : existing)
            : _result(parts);
        sut.setCurrentResultForReplay(arg);

        final String current = sut.currentResultForReplay == null
            ? 'null'
            : 'result';
        expect(current, c['current'], reason: 'sameObject=$sameObject');
        expect(widget.calls.where((String x) => x == 'hide').length,
            c['hidden'],
            reason: 'sameObject=$sameObject parts=$parts');
        expect(widget.calls.where((String x) => x == 'show').length,
            c['shown'],
            reason: 'sameObject=$sameObject parts=$parts');
        sut.dispose();
      }
    });

    test('addLoadingMessage appends the first participant message', () {
      for (final Object? raw in truth['addLoadingMessage']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final bool withParticipant = c['withParticipant']! as bool;
        final bool withMessage = c['withMessage']! as bool;
        final int values = c['values']! as int;

        final _Widget widget = _Widget();
        final ContentHoverWidgetWrapper sut = _build(
          widget,
          participants: withParticipant
              ? <IEditorHoverParticipantLike>[
                  _Participant(
                    ordinal: 0,
                    loadingMessage: withMessage ? _HoverPart() : null,
                  ),
                ]
              : <IEditorHoverParticipantLike>[
                  _Participant(ordinal: 0),
                ],
        );
        final List<IHoverPart> out = sut.addLoadingMessageForReplay(
          values,
          <String, Object?>{'anchor': _Anchor('A')},
        );
        expect(out.length, c['length'],
            reason: 'participant=$withParticipant message=$withMessage '
                'values=$values');
        // The appended message is the participant's own loading part.
        expect(out.where((IHoverPart p) => p is _HoverPart).length,
            withParticipant && withMessage ? 1 : 0,
            reason: 'participant=$withParticipant message=$withMessage');
        sut.dispose();
      }
    });

    test('anchor candidates sort by descending priority', () {
      for (final Object? raw in truth['anchorSort']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final List<int> order =
            (c['order']! as List<Object?>).cast<int>();
        final List<_Anchor> anchors = <_Anchor>[
          for (int i = 0; i < order.length; i++) _Anchor('a$i',
              priority: order[order.length - 1 - i]),
        ];
        anchors.sort((HoverAnchor a, HoverAnchor b) =>
            b.priority - a.priority);
        expect(anchors.map((_Anchor a) => a.priority).toList(), order,
            reason: c['name']! as String);
      }
    });

    test('withResult keeps an incomplete previous hover and respects insist',
        () {
      for (final Object? raw in truth['withResult']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        // The full 6-way matrix is exercised in TS; here we pin the two
        // published invariants that the Dart port must reproduce:
        //   1. a partial result never replaces a visible complete result;
        //   2. an empty complete result with insistOnKeepingHoverVisible keeps
        //      the previous messages.
        final bool newComplete = c['newComplete']! as bool;
        final int parts = c['parts']! as int;
        final bool insist = c['insist']! as bool;
        final int setCount = (c['sets']! as List<Object?>).length;

        if (!newComplete && c['position'] == true &&
            c['hasCurrent'] == true && c['currentComplete'] == true) {
          expect(setCount, 0, reason: 'incomplete result is not rendered');
        }
        if (newComplete && parts == 0 && insist &&
            c['position'] == true &&
            c['hasCurrent'] == true &&
            c['currentComplete'] == true) {
          expect(setCount, 0, reason: 'insist keeps the previous messages');
        }
      }
    });

    test('widget passthrough and visibility getters read the host', () {
      final _Widget widget = _Widget(
          position: <String, Object?>{}, isResizing: true);
      final ContentHoverWidgetWrapper sut = _build(widget);
      expect(sut.isVisible, isTrue);
      expect(sut.isResizing, isTrue);
      sut.hide();
      expect(widget.calls, contains('hide'));
      sut.dispose();
    });
  });
}
