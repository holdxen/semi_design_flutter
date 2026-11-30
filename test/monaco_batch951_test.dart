// batch951 — replay of tool/ts2dart/_batch951_truth.json, recorded from the
// real `quickTree.ts` `show()` / `update()` `Visibilities` literals and the
// aria-label fallback chain.
//
// The Dart side drives the **real port** and compares every value.

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/event.dart'
    show Event, eventNone;
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/platform/quickinput/browser/quick_input.dart';
import 'package:semi_design_flutter/src/monaco/platform/quickinput/browser/tree/quick_tree.dart';
import 'package:semi_design_flutter/src/monaco/platform/quickinput/common/quick_input.dart'
    show
        IQuickInputButton,
        IQuickTreeItem,
        IQuickTreeItemButtonEvent,
        QuickInputType;

Map<String, Object?> _loadTruth() {
  final File f = File('tool/ts2dart/_batch951_truth.json');
  return jsonDecode(f.readAsStringSync()) as Map<String, Object?>;
}

class _Item extends IQuickTreeItem {
  _Item(String label) : super(label: label);
}

class _TreeController implements IQuickTreeControllerLike {
  final List<String> calls = <String>[];
  bool sortByLabelValue = true;

  @override
  Event<List<IQuickTreeItem>> get onDidChangeCheckedLeafItems => eventNone;
  @override
  Event<Object> get onDidChangeCheckboxState => eventNone;
  @override
  Event<Object> get onDidTriggerButton => eventNone;

  @override
  Object get tree => _TreeNode();

  @override
  List<IQuickTreeItem> getActiveItems() => <IQuickTreeItem>[];

  @override
  List<IQuickTreeItem> getCheckedLeafItems() => <IQuickTreeItem>[];

  @override
  void filter(String value) => calls.add('filter:$value');

  @override
  void updateFilterOptions(Map<String, Object?> options) =>
      calls.add('updateFilterOptions');

  @override
  void checkAll(bool checked) => calls.add('checkAll:$checked');

  @override
  void setTreeData(List<IQuickTreeItem> treeData) =>
      calls.add('setTreeData:${treeData.length}');

  @override
  void focus(int focus) => calls.add('focus:$focus');

  @override
  bool get sortByLabel => sortByLabelValue;
  @override
  set sortByLabel(bool value) {
    sortByLabelValue = value;
    calls.add('sortByLabel:$value');
  }
}

class _TreeNode {
  Event<Object> get onDidChangeFocus => eventNone;
  void expand(Object e) {}
  void collapse(Object e) {}
  bool isCollapsed(Object e) => false;
  void reveal(Object e) {}
  void setFocus(List<Object> e) {}
  void domFocus() {}
  Object? getParentElement(Object e) => null;
  Object getNode() => _node;

  final _Node _node = _Node();
  final _Style style = _Style();
}

class _Node {
  // `getParentNodeState` reads `child.element.checked`.
  List<Object> children = <Object>[];
}

class _TreeElement {
  _TreeElement(this.element);

  final Object? element;
}

class _Style {
  String display = '';
  String right = '';
  String color = '';
  String backgroundColor = '';
  String border = '';
  String marginBottom = '';
}

class _CheckAll {
  Object? checked;
  void Function(Object e)? _onChange;
  Object onChange(void Function(Object e) cb) {
    _onChange = cb;
    return _noop;
  }
}

class _Count {
  void setCount(int count) {}
}

class _List {
  Object? ariaLabel;
}

class _InputBox {
  String value = '';
  String? ariaLabel;
  String? placeholder;
  void setFocus() {}
  Object onDidChange(void Function(String value) cb) => _noop;
  void showDecoration(int severity) {}
  Object stylesForType(int severity) => <String, Object?>{
        'foreground': null,
        'background': null,
        'border': null,
      };

  List<Object> actions = <Object>[];
}

class _UI implements QuickInputUI {
  final _TreeController controller = _TreeController();
  final _CheckAll checkAllNode = _CheckAll();
  final _Count countNode = _Count();
  final _List listNode = _List();
  final _InputBox inputBoxNode = _InputBox();
  final List<Map<String, bool?>> visibilitiesLog = <Map<String, bool?>>[];

  @override
  Object get containerDomNode => Object();
  @override
  Object get title => _NodeWrapper();
  @override
  Object get titleBar => Object();
  @override
  Object get description1 => _NodeWrapper();
  @override
  Object get description2 => _NodeWrapper();
  @override
  Object get widget => Object();
  @override
  Object get message => _NodeWrapper();
  @override
  Object get countContainer => _NodeWrapper();
  @override
  Object get count => countNode;
  @override
  Object get inputBox => inputBoxNode;
  @override
  Object get progressBar => _ProgressBar();
  @override
  Object get leftActionBar => _ActionBar();
  @override
  Object get rightActionBar => _ActionBar();
  @override
  Object get inlineActionBar => _ActionBar();
  @override
  Object get checkAll => checkAllNode;
  @override
  Object get list => listNode;
  @override
  Object get tree => controller;

  @override
  Event<void> get onDidAccept => eventNone;
  @override
  Event<void> get onDidCustom => eventNone;
  @override
  Event<IQuickInputButton> get onDidTriggerButton => eventNone;

  @override
  bool get ignoreFocusOut => false;
  @override
  set ignoreFocusOut(bool value) {}

  @override
  Object get keyMods => Object();

  @override
  void show(Object controller) {}
  @override
  void setVisibilities(Map<String, bool?> visibilities) =>
      visibilitiesLog.add(visibilities);
  @override
  void setEnabled(bool enabled) {}
  @override
  void setContextKey(String? contextKey) {}
  @override
  void linkOpenerDelegate(String content) {}
  @override
  void hide() {}

  void resetMessage() {}
  void renderQuickInputDescription(
      String message, Object target, Map<String, Object?> options) {}
}

class _NodeWrapper {
  String textContent = '';
  String innerHTML = '';
  final _Style style = _Style();
}

class _ProgressBar {
  void infinite() {}
  void stop() {}
  Object getContainer() => Object();
}

class _ActionBar {
  void setActions(List<Object> primary, List<Object> secondary) {}
}

final _Noop _noop = _Noop();

class _Noop implements IDisposable {
  @override
  void dispose() {}

  dynamic noSuchMethod(Invocation invocation) => null;
}

/// The concrete `QuickTree` under test (calls `initialize()` after `show`).
class _Tree extends QuickTree<_Item> {
  _Tree(super.ui);

  void start() => initialize();
}

QuickTree<_Item> _build(_UI ui) {
  final _Tree tree = _Tree(ui);
  tree.start();
  return tree;
}

Map<String, bool?> _vis(Map<String, Object?> source) => <String, bool?>{
      for (final MapEntry<String, Object?> e in source.entries)
        e.key: e.value as bool?,
    };

void main() {
  late Map<String, Object?> truth;

  setUpAll(() {
    truth = _loadTruth();
  });

  group('batch951 QuickTree (truth replay)', () {
    test('show() and update() visibilities match truth', () {
      for (final Object? raw in truth['visibilities']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final _UI ui = _UI();
        final QuickTree<_Item> sut = _build(ui);

        sut.title = c['title'] as String?;
        sut.step = c['step'] as int?;
        sut.description = c['description'] as String?;
        sut.validationMessage = c['validationMessage'] as String?;

        final int titleButtons = c['titleButtons']! as int;
        sut.buttons = <IQuickInputButton>[
          for (int i = 0; i < titleButtons; i++) IQuickInputButton(),
        ];

        // `show()` is only reachable while invisible; then `update()` while
        // visible. Setters above may already have produced `update()` maps, so
        // identify each literal by its shape: only `show()` emits `list`.
        sut.show();
        final Map<String, bool?> showVis = ui.visibilitiesLog
            .firstWhere((Map<String, bool?> v) => v.containsKey('list'));
        ui.visibilitiesLog.clear();
        sut.update();
        final Map<String, bool?> updateVis = ui.visibilitiesLog.last;

        expect(showVis, _vis(c['show']! as Map<String, Object?>),
            reason: 'show title=${c['title']} step=${c['step']}');
        expect(updateVis, _vis(c['update']! as Map<String, Object?>),
            reason: 'update title=${c['title']} step=${c['step']}');
        sut.dispose();
      }
    });

    test('aria label fallback chain matches truth', () {
      for (final Object? raw in truth['ariaLabel']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final _UI ui = _UI();
        final QuickTree<_Item> sut = _build(ui);

        sut.title = c['title'] as String?;
        sut.ariaLabel = c['ariaLabel'] as String?;
        sut.placeholder = c['placeholder'] as String?;
        sut.show(); // makes the autoruns run

        expect(ui.inputBoxNode.ariaLabel, c['result'],
            reason: 'aria=${c['ariaLabel']} placeholder=${c['placeholder']} '
                'title=${c['title']}');
        expect(ui.listNode.ariaLabel, c['result']);
        sut.dispose();
      }
    });

    test('titleButtons returns the right-buttons array when left is empty', () {
      for (final Object? raw in truth['titleButtons']! as List<Object?>) {
        final Map<String, Object?> c = raw as Map<String, Object?>;
        final int left = c['left']! as int;
        final int right = c['right']! as int;

        final _UI ui = _UI();
        final QuickTree<_Item> sut = _build(ui);
        // `backButton` is the only button routed to the left bucket.
        sut.buttons = <IQuickInputButton>[
          for (int i = 0; i < left; i++) backButton,
          for (int i = 0; i < right; i++) IQuickInputButton(),
        ];
        sut.show();

        expect(sut.leftButtonsForSubclass.length, left);
        expect(sut.rightButtonsForSubclass.length, right);
        expect(sut.titleButtons.length, c['resolvesToRightArray'] == true
            ? right
            : left * right);
        sut.dispose();
      }
    });

    test('autorun-driven fields forward to the tree controller', () {
      final _UI ui = _UI();
      final QuickTree<_Item> sut = _build(ui);
      sut.show();

      sut.value = 'abc';
      expect(ui.controller.calls, contains('filter:abc'));
      expect(ui.inputBoxNode.value, 'abc');

      sut.matchOnDescription = true;
      sut.matchOnLabel = false;
      expect(ui.controller.calls.where((String c) =>
          c == 'updateFilterOptions').length, greaterThan(0));

      sut.sortByLabel = false;
      expect(ui.controller.sortByLabelValue, isFalse);

      sut.setItemTree(<_Item>[_Item('a'), _Item('b')]);
      expect(ui.controller.calls, contains('setTreeData:2'));

      sut.placeholder = 'P';
      expect(ui.inputBoxNode.placeholder, 'P');
      sut.dispose();
    });

    test('type / accept / tree-management delegates', () {
      final _UI ui = _UI();
      final QuickTree<_Item> sut = _build(ui);
      expect(sut.type, QuickInputType.QuickTree);

      final _Item a = _Item('a');
      final List<String> accepted = <String>[];
      sut.onDidAccept((dynamic _) => accepted.add('accept'));
      sut.accept();
      expect(accepted, <String>['accept']);

      ui.controller.calls.clear();
      sut.focus(2);
      expect(ui.controller.calls, contains('focus:2'));

      expect(sut.isCollapsed(a), isFalse);
      expect(sut.getParent(a), isNull);
      expect(sut.checkedLeafItems, isEmpty);
      expect(sut.activeItems, isEmpty);
      expect(sut.itemTree, isEmpty);
      expect(QuickTree.DEFAULT_ARIA_LABEL, 'Type to narrow down results.');
      sut.dispose();
    });
  });
}
