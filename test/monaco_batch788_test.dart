// Replay test for batch788: markdownHoverParticipant.ts.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/markdown_hover_participant.dart'
    as sut;
import 'package:semi_design_flutter/src/monaco/editor/common/core/position.dart'
    show Position;
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/hover/browser/hover_types.dart'
    show HoverAnchor, HoverAnchorType;

class _Env {
  _Env();
  bool hasModel = true;
  int lineMaxColumn = 100;
  int lineLength = 50;
  int stopRenderingLineAfter = -1;
  bool showLongLineWarning = true;
  Object? maxTokenizationLineLength = 10000;

  sut.MarkdownHoverEnvironment build() => sut.MarkdownHoverEnvironment(
        hasModel: (Object editor) => hasModel,
        getModel: (Object editor) => Object(),
        getLineMaxColumn: (Object model, int line) => lineMaxColumn,
        getLineLength: (Object model, int line) => lineLength,
        getLanguageId: (Object model, int line, int column) => 'plaintext',
        getOption: (Object editor, Object option) => option.toString() == 'Instance of Object'
            ? Object()
            : Object(),
        stopRenderingAfter: (Object option) => stopRenderingLineAfter,
        hoverShowLongLineWarning: (Object option) => showLongLineWarning,
        configGetValue: (Object service, String key, Object options) =>
            key == 'editor.maxTokenizationLineLength' ? maxTokenizationLineLength : null,
        isEmptyMarkdown: (Object md) {
          final dynamic m = md;
          final String value;
          if (md is List) {
            value = md.map((Object? e) {
              final dynamic d = e;
              return (d is Map ? d['value'] : d.value) as String? ?? '';
            }).join();
          } else if (md is Map) {
            value = (md['value'] as String?) ?? '';
          } else {
            value = (m.value as String?) ?? '';
          }
          return value.isEmpty;
        },
        asArray: (Object value) => value is List ? value.cast<Object>() : <Object>[value],
        newMarkdownString: () => <String, Object?>{'value': ''},
        appendText: (Object md, String text) {
          (md as Map<String, Object?>)['value'] =
              ((md['value'] as String?) ?? '') + text;
          return md;
        },
        localize: (Object key, String template, List<Object?> args) {
          String s = template;
          for (int i = 0; i < args.length; i++) {
            s = s.replaceAll('{$i}', args[i].toString());
          }
          return s;
        },
      );
}

// ignore: library_private_types_in_public_api
sut.MarkdownHoverParticipant makeParticipant(_Env e) {
  final sut.MarkdownHoverEnvironment env = e.build();
  sut.markdownHoverEnvironment = env;
  return sut.MarkdownHoverParticipant(Object(), env);
}

// Anchor with type marker: RANGE = 0, non-range = 1.
HoverAnchor anchor(int type, int sl, int sc, int el, int ec) =>
    _Anchor(type, sl, sc, el, ec);

class _Anchor implements HoverAnchor {
  _Anchor(this.type, this.sl, this.sc, this.el, this.ec);
  @override
  final int type;
  final int sl, sc, el, ec;
  @override
  Range get range => Range(sl, sc, el, ec);
  @override
  int get priority => 0;
  @override
  bool equals(HoverAnchor other) => false;
  @override
  bool canAdoptVisibleHover(HoverAnchor lastAnchor, Position showAtPosition) => false;
}

class _Range {
  _Range(this.startLineNumber, this.startColumn, this.endLineNumber, this.endColumn);
  final int startLineNumber, startColumn, endLineNumber, endColumn;
}

class _Decoration {
  _Decoration(this.startLineNumber, this.startColumn, this.endLineNumber,
      this.endColumn, this.hoverMessage, this.beforeContentClassName,
      this.hoverMessageCopyContent);
  final int startLineNumber, startColumn, endLineNumber, endColumn;
  final Object? hoverMessage;
  final String? beforeContentClassName;
  final Object? hoverMessageCopyContent;
  Object get range => _Range(startLineNumber, startColumn, endLineNumber, endColumn);
  Object get options => _Options(this);
}

class _Options {
  _Options(this.d);
  final _Decoration d;
  Object? get hoverMessage => d.hoverMessage;
  String? get beforeContentClassName => d.beforeContentClassName;
  Object? get hoverMessageCopyContent => d.hoverMessageCopyContent;
}

Object decoration(int sl, int sc, int el, int ec, Object? hoverMessage,
        [bool before = false]) =>
    _Decoration(sl, sc, el, ec, hoverMessage, before ? 'b' : null, before ? 'copy' : null);

List<Object?> _rangeToJson(Object range) {
  if (range is _Range) {
    return <Object?>[range.startLineNumber, range.startColumn, range.endLineNumber, range.endColumn];
  }
  final dynamic r = range;
  return <Object?>[r.startLineNumber, r.startColumn, r.endLineNumber, r.endColumn];
}

Object? _norm(Object? v) {
  if (v == null) return null;
  if (v is String || v is num || v is bool) return v;
  if (v is List) return v.map((Object? e) => _norm(e)).toList();
  if (v is Map<String, Object?>) {
    return v.map((String k, Object? value) => MapEntry<String, Object?>(k, _norm(value)));
  }
  return v.toString();
}

void main() {
  final Map<String, Object?> truthDoc = jsonDecode(
      File('tool/ts2dart/batch788_truth.json').readAsStringSync())
      as Map<String, Object?>;
  // Build a case lookup from the truth list.
  final Map<String, Object?> byName = <String, Object?>{};
  for (final Object? raw in (truthDoc['cases'] as List<Object?>)) {
    final List<Object?> pair = raw as List<Object?>;
    byName[pair[0] as String] = pair[1];
  }

  Object? resultOf(Object? value) => _norm(value);

  group('batch788 replay', () {
    test('no_model', () {
      final _Env e = _Env();
      final sut.MarkdownHoverParticipant p = makeParticipant(e);
      final Object result = p.computeSync(anchor(99, 1, 1, 1, 5), <Object>[]);
      expect(resultOf((result as List).map((Object? h) => h).toList()), byName['no_model']);
    });

    test('compute_sync_basic', () {
      final _Env e = _Env();
      final sut.MarkdownHoverParticipant p = makeParticipant(e);
      final List<sut.MarkdownHover> result = p.computeSync(
        anchor(HoverAnchorType.Range, 1, 3, 1, 5),
        <Object>[
          decoration(1, 1, 1, 2, <String, Object?>{'value': 'hover A'}),
          decoration(1, 2, 1, 3, <String, Object?>{'value': 'hover B'}, true),
          decoration(1, 5, 1, 6, <String, Object?>{'value': ''}),
        ],
      );
      final Object mapped = result.map((sut.MarkdownHover h) => <String, Object?>{
        'range': _rangeToJson(h.range),
        'contents': h.contents.map((Object c) {
          final dynamic d = c;
          return d is Map ? d['value'] : d.value;
        }).toList(),
        'isBeforeContent': h.isBeforeContent,
        'ordinal': h.ordinal,
        'copyContent': h.copyContent,
      }).toList();
      expect(resultOf(mapped), byName['compute_sync_basic']);
    });

    test('compute_sync_stop_rendering', () {
      final _Env e = _Env()
        ..stopRenderingLineAfter = 20
        ..lineLength = 50;
      final sut.MarkdownHoverParticipant p = makeParticipant(e);
      final List<sut.MarkdownHover> result =
          p.computeSync(anchor(HoverAnchorType.Range, 1, 25, 1, 30), <Object>[]);
      final Object mapped = result.map((sut.MarkdownHover h) => <String, Object?>{
        'contents': h.contents.map((Object c) {
          final dynamic d = c;
          return d is Map ? d['value'] : d.value;
        }).toList(),
        'ordinal': h.ordinal,
      }).toList();
      expect(resultOf(mapped), byName['compute_sync_stop_rendering']);
    });

    test('compute_sync_max_tokenization', () {
      final _Env e = _Env()
        ..maxTokenizationLineLength = 40
        ..lineLength = 50;
      final sut.MarkdownHoverParticipant p = makeParticipant(e);
      final List<sut.MarkdownHover> result =
          p.computeSync(anchor(HoverAnchorType.Range, 1, 3, 1, 5), <Object>[]);
      final Object mapped = result.map((sut.MarkdownHover h) => <String, Object?>{
        'contents': h.contents.map((Object c) {
          final dynamic d = c;
          return d is Map ? d['value'] : d.value;
        }).toList(),
        'ordinal': h.ordinal,
      }).toList();
      expect(resultOf(mapped), byName['compute_sync_max_tokenization']);
    });

    test('compute_sync_no_warning', () {
      final _Env e = _Env()
        ..showLongLineWarning = false
        ..stopRenderingLineAfter = 20
        ..lineLength = 50;
      final sut.MarkdownHoverParticipant p = makeParticipant(e);
      final List<sut.MarkdownHover> result =
          p.computeSync(anchor(HoverAnchorType.Range, 1, 25, 1, 30), <Object>[]);
      final Object mapped = result.map((sut.MarkdownHover h) => h.contents).toList();
      expect(resultOf(mapped), byName['compute_sync_no_warning']);
    });

    test('is_valid_for_anchor', () {
      final sut.MarkdownHoverParticipant p = makeParticipant(_Env());
      final sut.MarkdownHover h = sut.MarkdownHover(
        p,
        // use a Range-like carrier with startColumn/endColumn
        Range(1, 2, 1, 8),
        <Object>[],
        false,
        0,
      );
      // HoverAnchor needs HoverAnchorType.Range == 1 in Dart (per hoverTypes.dart)
      final Object mapped = <String, Object?>{
        'inside': h.isValidForHoverAnchor(anchor(HoverAnchorType.Range, 1, 3, 1, 6)),
        'outside': h.isValidForHoverAnchor(anchor(HoverAnchorType.Range, 1, 1, 1, 10)),
        'nonRange': h.isValidForHoverAnchor(anchor(99, 1, 3, 1, 6)),
      };
      expect(resultOf(mapped), byName['is_valid_for_anchor']);
    });

    test('create_loading_message', () {
      final sut.MarkdownHoverParticipant p = makeParticipant(_Env());
      final sut.MarkdownHover h = p.createLoadingMessage(anchor(HoverAnchorType.Range, 1, 3, 1, 5));
      final Object mapped = <String, Object?>{
        'contents': h.contents.map((Object c) {
          final dynamic d = c;
          return d is Map ? d['value'] : d.value;
        }).toList(),
        'ordinal': h.ordinal,
        'isBeforeContent': h.isBeforeContent,
      };
      expect(resultOf(mapped), byName['create_loading_message']);
    });
  });
}
