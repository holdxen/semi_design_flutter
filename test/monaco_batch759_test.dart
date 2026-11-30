// 1:1 replay of editor/contrib/codelens/browser/codelensWidget.ts (357 lines)
// against truth produced by tool/ts2dart/_batch759_truth.cjs (real TS + fake
// editor / DOM / view-zone / widget / decoration services).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/common/core/range.dart'
    show Range;
import 'package:semi_design_flutter/src/monaco/editor/contrib/codelens/browser/codelens_widget.dart'
    as target;

final Map<String, Object?> _truth = (jsonDecode(
      File('tool/ts2dart/batch759_truth.json').readAsStringSync(),
    ) as Map)
    .cast<String, Object?>();

/// JS numbers and Dart ints/doubles must compare equal.
Object? _norm(Object? value) {
  if (value is num) return value.toDouble();
  if (value is List) return value.map(_norm).toList();
  if (value is Map) {
    return value.map<String, Object?>(
      (Object? key, Object? v) =>
          MapEntry<String, Object?>(key.toString(), _norm(v)),
    );
  }
  return value;
}

List<Object?>? _descRange(Range? range) => range == null
    ? null
    : <Object?>[
        range.startLineNumber,
        range.startColumn,
        range.endLineNumber,
        range.endColumn,
      ];

Map<String, Object?> _descCommand(Object? command) {
  if (command == null) return <String, Object?>{};
  final dynamic c = command;
  return <String, Object?>{
    'id': c.id,
    'title': c.title,
    'tooltip': c.tooltip,
  };
}

Map<String, Object?> _descData(target.CodeLensWidgetItem d) =>
    <String, Object?>{
      'range': _descRange(d.symbol.range),
      'command': d.symbol.command == null
          ? null
          : _descCommand(d.symbol.command),
      'label': d.symbol.label,
    };

Object? _descChild(Object? child) {
  if (child == null) return null;
  if (child is String) return <Object?>['text', child];
  if (child is Map && child['icon'] != null) {
    return <Object?>['icon', child['icon']];
  }
  try {
    final Object? id = (child as dynamic).id;
    if (id is String) return <Object?>['el', id];
  } catch (_) {
    // not an element carrier
  }
  return <Object?>['?', child.toString()];
}

List<List<Object?>> _normAttrs(Map<String, Object?>? attrs) {
  if (attrs == null) return <List<Object?>>[];
  final List<String> keys = attrs.keys.toList()..sort();
  return keys
      .map((String k) => <Object?>[
            k,
            attrs[k] == null ? 'null' : '${attrs[k]}',
          ])
      .toList();
}

// ---------------------------------------------------------------------------
// Recorded fakes.
// ---------------------------------------------------------------------------

class _ClassList {
  _ClassList(this.state, this.owner);

  final _State state;
  final _Element owner;
  final List<String> values = <String>[];

  void add(String name) {
    if (!values.contains(name)) values.add(name);
    state.classAdds.add(<Object?>[owner.id, name]);
  }

  void remove(String name) {
    values.remove(name);
  }
}

class _Element {
  _Element(this.state, this.id, this.tag, this.source);

  final _State state;
  final String id;
  final String tag;
  final String source;
  final Map<String, String> attributes = <String, String>{};
  final List<Object?> children = <Object?>[];
  _Element? parentElement;
  String className = '';
  late final _ClassList classList = _ClassList(state, this);

  void setAttribute(String key, String value) => attributes[key] = value;

  bool hasAttribute(String key) => attributes.containsKey(key);
}

class _Command {
  _Command(this.id, this.title, this.tooltip);

  final String? id;
  final String title;
  final Object? tooltip;
}

class _State {
  int nextId = 1;
  int nextZoneId = 1;
  int nextDecId = 1;

  final Map<String, _Element> elements = <String, _Element>{};
  final List<Object?> elementCreates = <Object?>[];
  final List<Object?> dollarCreates = <Object?>[];
  final List<Object?> resets = <Object?>[];
  final List<Object?> classAdds = <Object?>[];
  final List<Object?> zoneEvents = <Object?>[];
  final List<Object?> editorEvents = <Object?>[];
  final List<Object?> deltaDecorations = <Object?>[];
  int heightCallbacks = 0;
  final List<Object?> labelRenders = <Object?>[];
  final Map<int, int> firstNonWhitespace = <int, int>{};
  final Map<String, List<int>?> decorationRanges = <String, List<int>?>{};

  _Element createElement(String tag) {
    final _Element el = _Element(this, 'e${nextId++}', tag, 'createElement');
    elements[el.id] = el;
    elementCreates.add(<Object?>[el.id, tag, 'createElement']);
    return el;
  }

  void _attach(_Element parent, Object? child) {
    if (child is _Element) child.parentElement = parent;
    parent.children.add(child);
  }

  _Element dollar(String tag, Map<String, Object?>? attrs,
      List<Object?> children) {
    final _Element el = _Element(this, 'e${nextId++}', tag, 'dollar');
    elements[el.id] = el;
    elementCreates.add(<Object?>[el.id, tag, 'dollar']);
    if (attrs != null) {
      for (final String k in attrs.keys.toList()..sort()) {
        el.setAttribute(k, attrs[k] == null ? 'null' : '${attrs[k]}');
      }
    }
    for (final Object? child in children) {
      _attach(el, child);
    }
    dollarCreates.add(<Object?>[
      el.id,
      tag,
      _normAttrs(attrs),
      children.map(_descChild).toList(),
    ]);
    return el;
  }

  void reset(Object node, List<Object?> children) {
    final _Element el = node as _Element;
    el.children.clear();
    for (final Object? child in children) {
      _attach(el, child);
    }
    resets.add(<Object?>[el.id, children.map(_descChild).toList()]);
  }

  List<Object?> renderLabelWithIcons(String title) {
    labelRenders.add(title);
    final List<Object?> out = <Object?>[];
    final RegExp re = RegExp(r'\$\(([\w-]+)\)');
    int last = 0;
    for (final RegExpMatch m in re.allMatches(title)) {
      if (m.start > last) out.add(title.substring(last, m.start));
      out.add(<String, Object?>{'icon': m.group(1)!});
      last = m.end;
    }
    if (last < title.length) out.add(title.substring(last));
    return out;
  }

  Map<String, Object?> snapshot() => <String, Object?>{
        'elementCreates': elementCreates,
        'dollarCreates': dollarCreates,
        'resets': resets,
        'classAdds': classAdds,
        'zoneEvents': zoneEvents,
        'editorEvents': editorEvents,
        'deltaDecorations': deltaDecorations,
        'heightCallbacks': heightCallbacks,
        'labelRenders': labelRenders,
      };
}

target.CodeLensWidgetEnvironment _installHooks(_State state) =>
    target.CodeLensWidgetEnvironment(
      createElement: state.createElement,
      dollar: state.dollar,
      reset: state.reset,
      renderLabelWithIcons: state.renderLabelWithIcons,
    );

List<List<Object?>> _describeAttrs(Object node) {
  final Map<String, String> attrs = (node as dynamic).attributes as Map<String, String>;
  final List<String> keys = attrs.keys.toList()..sort();
  return keys.map((String k) => <Object?>[k, attrs[k]]).toList();
}

Map<String, Object?> _describeZone(Object zone) {
  final dynamic z = zone;
  final _Element node = z.domNode as _Element;
  return <String, Object?>{
    'afterLineNumber': z.afterLineNumber,
    'afterColumn': z.afterColumn,
    'heightInPx': z.heightInPx,
    'suppressMouseDown': z.suppressMouseDown,
    'domNodeId': node.id,
    'domClasses': node.classList.values.toList(),
    'domAttrs': _describeAttrs(node),
    'lastHeight': z.lastHeightForReplay,
  };
}

class _Model {
  _Model(this.state);

  final _State state;

  int getLineFirstNonWhitespaceColumn(int line) =>
      state.firstNonWhitespace[line] ?? 1;

  Object? getDecorationRange(String? id) {
    if (id == null || !state.decorationRanges.containsKey(id)) return null;
    final List<int>? r = state.decorationRanges[id];
    if (r == null) return null;
    return Range(r[0], r[1], r[2], r[3]);
  }
}

class _Editor {
  _Editor(this.state) : model = _Model(state);

  final _State state;
  final _Model model;

  _Model getModel() => model;

  void addContentWidget(Object widget) =>
      state.editorEvents.add(<Object?>[
        'addContentWidget', (widget as dynamic).getId(),
      ]);

  void layoutContentWidget(Object widget) =>
      state.editorEvents.add(<Object?>[
        'layoutContentWidget', (widget as dynamic).getId(),
      ]);

  void removeContentWidget(Object widget) =>
      state.editorEvents.add(<Object?>[
        'removeContentWidget', (widget as dynamic).getId(),
      ]);
}

class _ZoneAccessor {
  _ZoneAccessor(this.state);

  final _State state;
  final List<Object> zones = <Object>[];

  String addZone(Object zone) {
    final String id = 'zone${state.nextZoneId++}';
    zones.add(zone);
    state.zoneEvents.add(<Object?>['add', id, _describeZone(zone)]);
    return id;
  }

  void removeZone(String id) =>
      state.zoneEvents.add(<Object?>['remove', id]);

  void layoutZone(String id) =>
      state.zoneEvents.add(<Object?>['layout', id]);
}

class _DecorationAccessor {
  _DecorationAccessor(this.state);

  final _State state;

  List<String> deltaDecorations(List<String> remove,
      List<target.CodeLensDecoration> add) {
    final List<String> ids =
        add.map((_) => 'dec${state.nextDecId++}').toList();
    final List<Object?> optionsList = <Object?>[];
    final List<Object?> ranges = <Object?>[];
    for (final target.CodeLensDecoration d in add) {
      ranges.add(_descRange(d.range));
      final Object? raw = d.options;
      if (raw == null) {
        optionsList.add(null);
      } else {
        final Map<dynamic, dynamic> opts = raw as Map<dynamic, dynamic>;
        final Map<String, Object?> normalized = <String, Object?>{};
        for (final String key in <String>[
          'collapseOnReplaceEdit',
          'description',
          'tag',
        ]) {
          if (opts[key] != null) normalized[key] = opts[key];
        }
        optionsList.add(normalized);
      }
    }
    final List<Object?> added = <Object?>[];
    for (int i = 0; i < add.length; i++) {
      added.add(<String, Object?>{
        'range': ranges[i],
        'options': optionsList[i],
      });
    }
    state.deltaDecorations.add(<Object?>[
      remove.toList(),
      added,
      ids,
    ]);
    return ids;
  }
}

target.CodeLensWidgetItem _lens(int line, int column, String? id, String? title,
        Object? tooltip) =>
    target.CodeLensWidgetItem(
      target.CodeLensSymbol(
        Range(line, column, line, column + 4),
        title == null ? null : _Command(id, title, tooltip),
      ),
      <String, Object?>{},
    );

Map<String, Object?> _snapshot(_State state, target.CodeLensWidget widget,
        target.CodeLensHelper helper,
        [Map<String, Object?> extra = const <String, Object?>{}]) =>
    <String, Object?>{
      'env': state.snapshot(),
      'state': <String, Object?>{
        ...widget.truthSnapshot(helper),
        ...extra,
      },
    };

Map<String, Object?> _runCase(String name, _State state) {
  final _Editor editor = _Editor(state);
  switch (name) {
    case 'constructorWithCommands':
      state.firstNonWhitespace[5] = 3;
      final List<target.CodeLensWidgetItem> data =
          <target.CodeLensWidgetItem>[
        _lens(5, 3, 'a1', 'Run All', 'Run all tests'),
        _lens(5, 12, null, 'Debug', null),
        _lens(6, 1, null, null, null),
      ];
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final _ZoneAccessor zones = _ZoneAccessor(state);
      final target.CodeLensWidget widget = target.CodeLensWidget(
        data, editor, helper, zones, 22,
        () => state.heightCallbacks += 100,
      );
      helper.commit(_DecorationAccessor(state));
      return _snapshot(state, widget, helper, <String, Object?>{
        'visible': widget.viewZoneForReplay.isVisible(),
        'position':
            (widget.truthSnapshot(helper)['widget'] as Map?)?['position'],
      });

    case 'constructorNoCommands':
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[_lens(3, 1, null, null, null)],
        editor, helper, _ZoneAccessor(state), 18,
        () => state.heightCallbacks += 100,
      );
      helper.commit(_DecorationAccessor(state));
      return _snapshot(state, widget, helper, <String, Object?>{
        'visible': widget.viewZoneForReplay.isVisible(),
      });

    case 'updateCommandsAnimated':
      state.firstNonWhitespace[8] = 5;
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[_lens(8, 1, null, null, null)],
        editor, helper, _ZoneAccessor(state), 20, () {},
      );
      helper.commit(_DecorationAccessor(state));
      widget.updateCommands(<Object?>[
        target.CodeLensSymbol(
          Range(8, 1, 8, 5),
          _Command('cmd1', ' \$(gear)  Fix  ', 'Fix it'),
        ),
      ]);
      final Map<String, Object?> widgetState =
          (widget.truthSnapshot(helper)['widget'] as Map).cast<String, Object?>();
      return _snapshot(state, widget, helper, <String, Object?>{
        'isEmptyAfter': widgetState['isEmpty'],
        'classes': widgetState['classes'],
      });

    case 'getCommandParentCheck':
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[_lens(2, 1, 'k1', 'Key', 'tip')],
        editor, helper, _ZoneAccessor(state), 15, () {},
      );
      helper.commit(_DecorationAccessor(state));
      final _Element domNode = state.elements[
              (widget.truthSnapshot(helper)['widget'] as Map)['domNodeId']
                  as String]!;
      final _Element good = state.createElement('a')..setAttribute('id', 'k1');
      good.parentElement = domNode;
      final _Element wrongParent =
          state.createElement('a')..setAttribute('id', 'k1');
      final _Element unknown =
          state.createElement('a')..setAttribute('id', 'zzz');
      unknown.parentElement = domNode;
      final List<Object?> results = <Object?>[
        widget.getCommand(good),
        widget.getCommand(wrongParent),
        widget.getCommand(unknown),
      ];
      return _snapshot(state, widget, helper, <String, Object?>{
        'getCommands': results
            .map((Object? c) => c == null ? null : _descCommand(c))
            .toList(),
      });

    case 'viewZoneHeights':
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[_lens(4, 1, 'z', 'Z', null)],
        editor, helper, _ZoneAccessor(state), 16,
        () => state.heightCallbacks++,
      );
      helper.commit(_DecorationAccessor(state));
      final target.CodeLensViewZone zone = widget.viewZoneForReplay;
      zone.onComputedHeight(20);
      zone.onComputedHeight(20);
      zone.onComputedHeight(24);
      final bool visibleBefore = zone.isVisible();
      (zone.domNode as _Element).setAttribute('monaco-visible-view-zone', '1');
      final bool visibleWithAttr = zone.isVisible();
      zone.onComputedHeight(0);
      final bool visibleAfterZero = zone.isVisible();
      return _snapshot(state, widget, helper, <String, Object?>{
        'visibleBefore': visibleBefore,
        'visibleWithAttr': visibleWithAttr,
        'visibleAfterZero': visibleAfterZero,
      });

    case 'disposeWithAccessor':
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[_lens(7, 3, 'd', 'Dispose', null)],
        editor, helper, _ZoneAccessor(state), 19, () {},
      );
      helper.commit(_DecorationAccessor(state));
      widget.dispose(helper, _ZoneAccessor(state));
      return _snapshot(state, widget, helper, <String, Object?>{
        'isDisposed': widget.isDisposed(),
        'dataAfter': widget.truthSnapshot(helper)['data'],
      });

    case 'disposeWithoutAccessor':
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[
          _lens(7, 3, 'd', 'Dispose', null),
          _lens(8, 1, null, null, null),
        ],
        editor, helper, _ZoneAccessor(state), 19, () {},
      );
      helper.commit(_DecorationAccessor(state));
      widget.dispose(helper);
      return _snapshot(state, widget, helper, <String, Object?>{
        'isDisposed': widget.isDisposed(),
      });

    case 'isValidMatching':
      final List<target.CodeLensWidgetItem> data =
          <target.CodeLensWidgetItem>[
        _lens(5, 3, 'a', 'A', null),
        _lens(6, 1, null, null, null),
      ];
      data[1].symbol.range = Range(6, 1, 6, 1);
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        data, editor, helper, _ZoneAccessor(state), 21, () {},
      );
      helper.commit(_DecorationAccessor(state));
      state.decorationRanges['dec1'] = <int>[5, 3, 5, 7];
      state.decorationRanges['dec2'] = <int>[6, 1, 6, 1];
      final bool valid = widget.isValid();
      state.decorationRanges['dec1'] = <int>[5, 3, 5, 3];
      final bool validAfterMismatch = widget.isValid();
      state.decorationRanges['dec1'] = null;
      final bool validAfterMissing = widget.isValid();
      state.decorationRanges['dec2'] = <int>[6, 1, 6, 5];
      final bool validAfterAllMismatch = widget.isValid();
      return _snapshot(state, widget, helper, <String, Object?>{
        'valid': valid,
        'validAfterMismatch': validAfterMismatch,
        'validAfterMissing': validAfterMissing,
        'validAfterAllMismatch': validAfterAllMismatch,
      });

    case 'updateCodeLensSymbols':
      final List<target.CodeLensWidgetItem> data =
          <target.CodeLensWidgetItem>[
        _lens(2, 1, 'a', 'A', null),
        _lens(3, 1, 'b', 'B', null),
      ];
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        data, editor, helper, _ZoneAccessor(state), 17, () {},
      );
      helper.commit(_DecorationAccessor(state));
      widget.contentWidgetForReplay!.withCommands(
        <Object?>[data[0].symbol], false,
      );
      final List<target.CodeLensWidgetItem> next =
          <target.CodeLensWidgetItem>[
        _lens(9, 2, 'c', 'C', 'new tip'),
        _lens(10, 1, null, null, null),
      ];
      widget.updateCodeLensSymbols(next, helper);
      final Map<String, Object?> beforeCommit = _snapshot(state, widget, helper);
      helper.commit(_DecorationAccessor(state));
      return _snapshot(state, widget, helper, <String, Object?>{
        'beforeCommit': beforeCommit,
      });

    case 'updateHeightWithWidget':
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[_lens(4, 1, 'h', 'H', null)],
        editor, helper, _ZoneAccessor(state), 12, () {},
      );
      helper.commit(_DecorationAccessor(state));
      widget.updateHeight(33, _ZoneAccessor(state));
      return _snapshot(state, widget, helper);

    case 'updateHeightNoWidget':
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[_lens(4, 1, null, null, null)],
        editor, helper, _ZoneAccessor(state), 12, () {},
      );
      helper.commit(_DecorationAccessor(state));
      widget.updateHeight(27, _ZoneAccessor(state));
      return _snapshot(state, widget, helper);

    case 'computeIfNecessaryInvisible':
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[_lens(4, 1, 'c', 'C', null)],
        editor, helper, _ZoneAccessor(state), 14, () {},
      );
      helper.commit(_DecorationAccessor(state));
      final List<target.CodeLensWidgetItem>? computed =
          widget.computeIfNecessary(editor.model);
      return _snapshot(state, widget, helper, <String, Object?>{
        'computed': computed?.length,
      });

    case 'computeIfNecessaryVisible':
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[
          _lens(4, 1, 'c1', 'C1', null),
          _lens(5, 3, 'c2', 'C2', null),
        ],
        editor, helper, _ZoneAccessor(state), 14, () {},
      );
      helper.commit(_DecorationAccessor(state));
      (widget.viewZoneForReplay.domNode as _Element)
          .setAttribute('monaco-visible-view-zone', '1');
      state.decorationRanges['dec1'] = <int>[11, 2, 11, 9];
      state.decorationRanges['dec2'] = null;
      final List<target.CodeLensWidgetItem>? computed =
          widget.computeIfNecessary(editor.model);
      return _snapshot(state, widget, helper, <String, Object?>{
        'computed': computed?.map(_descData).toList(),
      });

    case 'getLineNumber':
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[_lens(4, 1, 'g', 'G', null)],
        editor, helper, _ZoneAccessor(state), 14, () {},
      );
      helper.commit(_DecorationAccessor(state));
      state.decorationRanges['dec1'] = <int>[7, 1, 7, 5];
      final int lineNumber = widget.getLineNumber();
      state.decorationRanges['dec1'] = null;
      final int lineNumberMissing = widget.getLineNumber();
      return _snapshot(state, widget, helper, <String, Object?>{
        'lineNumber': lineNumber,
        'lineNumberMissing': lineNumberMissing,
      });

    case 'updateValid':
      state.firstNonWhitespace[10] = 4;
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[_lens(3, 1, 'u', 'U', null)],
        editor, helper, _ZoneAccessor(state), 20, () {},
      );
      helper.commit(_DecorationAccessor(state));
      state.decorationRanges['dec1'] = <int>[10, 1, 10, 6];
      widget.update(_ZoneAccessor(state));
      return _snapshot(state, widget, helper, <String, Object?>{
        'valid': widget.isValid(),
      });

    case 'updateInvalid':
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[_lens(3, 1, 'u', 'U', null)],
        editor, helper, _ZoneAccessor(state), 20, () {},
      );
      helper.commit(_DecorationAccessor(state));
      state.decorationRanges['dec1'] = <int>[10, 1, 10, 1];
      widget.update(_ZoneAccessor(state));
      return _snapshot(state, widget, helper, <String, Object?>{
        'valid': widget.isValid(),
      });

    case 'codeLensHelperCommit':
      final target.CodeLensHelper helper = target.CodeLensHelper();
      final target.CodeLensWidget widget = target.CodeLensWidget(
        <target.CodeLensWidgetItem>[_lens(4, 1, 'x', 'X', null)],
        editor, helper, _ZoneAccessor(state), 14, () {},
      );
      final target.CodeLensHelper extra = target.CodeLensHelper();
      final List<Object?> ids = <Object?>[];
      extra.addDecoration(
        target.CodeLensDecoration(Range(1, 1, 1, 5), <String, Object?>{'tag': 'extra'}),
        (String id) => ids.add(<Object?>['first', id]),
      );
      extra.removeDecoration('old1');
      extra.addDecoration(
        target.CodeLensDecoration(
            Range(2, 1, 2, 2), <String, Object?>{'tag': 'extra2'}),
        (String id) => ids.add(<Object?>['second', id]),
      );
      extra.commit(_DecorationAccessor(state));
      return _snapshot(state, widget, helper, <String, Object?>{
        'callbackIds': ids,
        'helperAdds': extra.truthSnapshot()['addDecorations'],
        'helperRemoves': extra.truthSnapshot()['removeDecorations'],
      });

    default:
      throw StateError('unknown truth case: $name');
  }
}

void main() {
  final List<Object?> cases = _truth['cases']! as List<Object?>;
  for (final Object? raw in cases) {
    final List<Object?> entry = raw as List<Object?>;
    final String name = entry[0] as String;
    final Object? expected = _norm(jsonDecode(
      (((entry[1] as Map<String, Object?>)['asserts'] as List<Object?>)[0]
              as List<Object?>)[1] as String,
    ));

    test('case: $name', () {
      final _State state = _State();
      target.codeLensWidgetEnvironment = _installHooks(state);
      target.CodeLensContentWidget.resetIdPoolForReplay();
      final Object? actual = _norm(_runCase(name, state));
      expect(actual, equals(expected), reason: name);
    });
  }
}
