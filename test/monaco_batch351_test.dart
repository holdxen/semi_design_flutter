import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor/browser/services/code_editor_service.dart'
    show ICodeEditorService;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/diff_editor/commands.dart'
    as cmd;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/platform/actions/common/actions.dart'
    show MenuId;
import 'package:semi_design_flutter/src/monaco/platform/configuration/common/configuration.dart'
    show IConfigurationService;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show ServiceIdentifier, ServicesAccessor;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch351_truth.json').readAsStringSync())
        as Map<String, dynamic>;

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();
Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

Object? _stable(Object? value) =>
    value is _Labeled ? value.label : value;

class _Labeled {
  const _Labeled(this.label);
  final String label;
}

class _Uri extends _Labeled {
  const _Uri(super.label, this.value);
  final String value;

  @override
  String toString() => value;
}

class _Model {
  const _Model(this.uri);
  final _Uri uri;
}

class _CodeEditor extends _Labeled {
  _CodeEditor(this.h, super.label, this.uriString, [this.inDiffEditor = false]);

  final _Harness h;
  final String? uriString;
  final bool inDiffEditor;

  _Model? getModel() {
    h.modelCalls.add(<Object?>[label, uriString]);
    if (uriString == null) return null;
    return _Model(_Uri(label, uriString!));
  }

  bool getOption(int id) {
    h.getOptionCalls.add(<Object?>[label, id]);
    return inDiffEditor;
  }
}

class _DomNode {
  const _DomNode(this.owner);
  final _FakeDiffEditor owner;

  bool contains(Object? element) {
    owner.h.containsCalls
        .add(<Object?>[owner.label, _stable(element)]);
    return owner.containsActive &&
        identical(element, owner.h.activeElement);
  }
}

class _FakeDiffEditor extends _Labeled {
  _FakeDiffEditor(
    this.h,
    super.label, {
    this.isWidget = false,
    this.containsActive = false,
    this.original,
    this.modified,
  });

  final _Harness h;
  final bool isWidget;
  final bool containsActive;
  _CodeEditor? original;
  _CodeEditor? modified;

  _DomNode getContainerDomNode() => _DomNode(this);
  _CodeEditor? getOriginalEditor() => original;
  _CodeEditor? getModifiedEditor() => modified;

  Map<String, Object?> mapToOtherSide() {
    h.events.add(<Object?>['mapToOtherSide', label]);
    return <String, Object?>{'destinationSelection': 'destSelA'};
  }

  void switchSide() => h.events.add(<Object?>['switchSide', label]);
  void exitCompareMove() => h.events.add(<Object?>['exitCompareMove', label]);
  void collapseAllUnchangedRegions() =>
      h.events.add(<Object?>['collapseAllUnchangedRegions', label]);
  void showAllUnchangedRegions() =>
      h.events.add(<Object?>['showAllUnchangedRegions', label]);
  void revertFocusedRangeMappings() =>
      h.events.add(<Object?>['revertFocusedRangeMappings', label]);

  void revertRangeMappings(List<Object?> changes) {
    h.events
        .add(<Object?>['revertRangeMappings', label, changes.toList()]);
  }

  void accessibleDiffViewerNext() =>
      h.events.add(<Object?>['accessibleDiffViewerNext', label]);
  void accessibleDiffViewerPrev() =>
      h.events.add(<Object?>['accessibleDiffViewerPrev', label]);
}

class _DryRunArg {
  const _DryRunArg(this.dryRun);
  final bool dryRun;
}

class _Mapping {
  const _Mapping(this.innerChanges);
  final List<Object?>? innerChanges;
}

class _ToolbarArg {
  const _ToolbarArg(this.originalUri, this.modifiedUri, this.mapping);
  final Object originalUri;
  final Object modifiedUri;
  final Object mapping;
}

class _ConfigService {
  const _ConfigService(this.h);
  final _Harness h;

  Object? getValue(String key, [Object? defaultValue]) {
    h.configGets.add(<Object?>[key, defaultValue]);
    return h.configValues[key];
  }

  void updateValue(String key, Object? value) {
    h.configUpdates.add(<Object?>[key, value]);
  }
}

class _CodeEditorService {
  const _CodeEditorService(this.h);
  final _Harness h;

  List<Object?> listDiffEditors() {
    h.listCalls++;
    return h.editors;
  }
}

class _Accessor implements ServicesAccessor {
  const _Accessor(this.h);
  final _Harness h;

  @override
  Object? get(ServiceIdentifier id) {
    if (identical(id, IConfigurationService)) {
      h.tokens.add('configurationService');
      return h.configService;
    }
    if (identical(id, ICodeEditorService)) {
      h.tokens.add('codeEditorService');
      return h.codeEditorService;
    }
    return null;
  }
}

class _Harness {
  _Harness() {
    configService = _ConfigService(this);
    codeEditorService = _CodeEditorService(this);
    cmd.configureActiveElementForReplay(() {
      activeCalls++;
      return activeElement;
    });
    cmd.configureDiffEditorWidgetCheckForReplay(
      (Object? value) => value is _FakeDiffEditor && value.isWidget,
    );
  }

  final List<Object?> events = <Object?>[];
  final List<String> tokens = <String>[];
  final List<Object?> containsCalls = <Object?>[];
  final List<Object?> modelCalls = <Object?>[];
  final List<Object?> getOptionCalls = <Object?>[];
  final List<Object?> configGets = <Object?>[];
  final List<Object?> configUpdates = <Object?>[];
  final Map<String, Object?> configValues = <String, Object?>{};
  final List<Object?> editors = <Object?>[];

  int activeCalls = 0;
  int listCalls = 0;
  Object? activeElement;
  late final _ConfigService configService;
  late final _CodeEditorService codeEditorService;

  ServicesAccessor get accessor => _Accessor(this);

  _FakeDiffEditor addWidget(
    String label, {
    bool containsActive = true,
    _CodeEditor? original,
    _CodeEditor? modified,
  }) {
    final _FakeDiffEditor editor = _FakeDiffEditor(
      this,
      label,
      isWidget: true,
      containsActive: containsActive,
      original: original,
      modified: modified,
    );
    editors.add(editor);
    return editor;
  }

  _FakeDiffEditor addPlain(
    String label, {
    bool containsActive = true,
  }) {
    final _FakeDiffEditor editor = _FakeDiffEditor(
      this,
      label,
      containsActive: containsActive,
    );
    editors.add(editor);
    return editor;
  }
}

Map<String, dynamic> _desc(Object action) =>
    (action as dynamic).desc as Map<String, dynamic>;

Map<String, Object?> _localized(Object? value) {
  if (value == null) {
    return <String, Object?>{'value': null, 'original': null};
  }
  if (value is Map) {
    return <String, Object?>{
      'value': value['value'],
      'original': value['original'],
    };
  }
  final dynamic localized = value;
  return <String, Object?>{
    'value': localized.value,
    'original': localized.original,
  };
}

Object? _exprKey(Object? value) {
  if (value == null) return null;
  if (value is Map) return value['key'];
  return (value as dynamic).key;
}

Object? _iconId(Object? value) {
  if (value == null) return null;
  return (value as dynamic).id;
}

void _expectDesc(Object action, Map<String, dynamic> truth) {
  final Map<String, dynamic> desc = _desc(action);
  expect(desc['id'], truth['id']);
  expect(_localized(desc['title']), _localized(truth['title']));
  expect(_iconId(desc['icon']), truth['icon']);
  expect(_exprKey(desc['toggled']), _exprKey(truth['toggled']));
  expect(_exprKey(desc['precondition']), _exprKey(truth['precondition']));
  expect(desc['f1'], truth['f1']);
  expect(_localized(desc['category']), _localized(truth['category']));

  final Object? menuTruth = truth['menu'];
  final Object? menu = desc['menu'];
  if (menuTruth == null) {
    expect(menu, isNull);
  } else {
    final Map<String, dynamic> tm = _truthMap(menuTruth);
    final Map<String, Object?> dm = (menu as Map).cast<String, Object?>();
    expect(_exprKey(dm['when']), _truthMap(tm['when'])['key']);
    expect((dm['id'] as MenuId).id, tm['id']);
    expect(dm['order'], tm['order']);
    expect(dm['group'], tm['group']);
  }

  final Object? kbTruth = truth['keybinding'];
  final Object? kb = desc['keybinding'];
  if (kbTruth == null) {
    expect(kb, isNull);
  } else {
    final Map<String, dynamic> tk = _truthMap(kbTruth);
    final Map<String, Object?> dk = (kb as Map).cast<String, Object?>();
    expect(dk['primary'], tk['primary']);
    expect(dk['weight'], tk['weight']);
    expect(dk['when'], tk['when']);
  }
}

void main() {
  group('diff_editor/commands.ts descriptors', () {
    final Map<String, dynamic> descriptors =
        _truthMap(_truth['descriptors']);
    for (final String name in descriptors.keys) {
      test('$name descriptor matches transpiled source', () {
        final Object action = switch (name) {
          'ToggleCollapseUnchangedRegions' =>
            cmd.ToggleCollapseUnchangedRegions(),
          'ToggleShowMovedCodeBlocks' => cmd.ToggleShowMovedCodeBlocks(),
          'ToggleUseInlineViewWhenSpaceIsLimited' =>
            cmd.ToggleUseInlineViewWhenSpaceIsLimited(),
          'SwitchSide' => cmd.SwitchSide(),
          'ExitCompareMove' => cmd.ExitCompareMove(),
          'CollapseAllUnchangedRegions' => cmd.CollapseAllUnchangedRegions(),
          'ShowAllUnchangedRegions' => cmd.ShowAllUnchangedRegions(),
          'RevertHunkOrSelection' => cmd.RevertHunkOrSelection(),
          'AccessibleDiffViewerNext' => cmd.AccessibleDiffViewerNext(),
          'AccessibleDiffViewerPrev' => cmd.AccessibleDiffViewerPrev(),
          _ => throw StateError('unknown action $name'),
        };
        _expectDesc(action, _truthMap(_truthMap(descriptors[name])['desc']));
      });
    }

    test('static ids and localize2 keys match truth', () {
      final Map<String, dynamic> statics = _truthMap(_truth['statics']);
      expect(cmd.AccessibleDiffViewerNext.id,
          statics['AccessibleDiffViewerNext.id']);
      expect(cmd.AccessibleDiffViewerPrev.id,
          statics['AccessibleDiffViewerPrev.id']);
      for (final String name in descriptors.keys) {
        final List<Object?> calls =
            _truthList(_truthMap(descriptors[name])['localizeCalls']);
        for (final Object? call in calls) {
          final List<Object?> c = _truthList(call);
          expect(c.length, 2);
          expect(c[1] is String, isTrue);
        }
      }
    });
  });

  group('diff_editor/commands.ts toggle actions', () {
    final Map<String, Object?> keys = <String, Object?>{
      'ToggleCollapseUnchangedRegions':
          'diffEditor.hideUnchangedRegions.enabled',
      'ToggleShowMovedCodeBlocks': 'diffEditor.experimental.showMoves',
      'ToggleUseInlineViewWhenSpaceIsLimited':
          'diffEditor.useInlineViewWhenSpaceIsLimited',
    };
    for (final String name in keys.keys) {
      final List<Object?> scenarios =
          _truthList(_truthMap(_truth['toggles'])[name]);
      for (final Object? entry in scenarios) {
        final Map<String, dynamic> truth = _truthMap(entry);
        test('$name toggles from ${truth['initial']}', () {
          final _Harness h = _Harness();
          h.configValues[keys[name] as String] = truth['initial'];
          final Object action = switch (name) {
            'ToggleCollapseUnchangedRegions' =>
              cmd.ToggleCollapseUnchangedRegions(),
            'ToggleShowMovedCodeBlocks' => cmd.ToggleShowMovedCodeBlocks(),
            _ => cmd.ToggleUseInlineViewWhenSpaceIsLimited(),
          };
          (action as dynamic).run(h.accessor);
          expect(h.tokens, equals(_truthList(truth['tokens'])));
          expect(h.configGets, equals(_truthList(truth['gets'])));
          expect(h.configUpdates, equals(_truthList(truth['updates'])));
        });
      }
    }
  });

  group('diff_editor/commands.ts SwitchSide', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['switchSide']);
    for (final String kind in scenarios.keys) {
      test('SwitchSide $kind', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[kind]);
        final _Harness h = _Harness();
        if (kind != 'noActive') {
          h.activeElement = const _Labeled('activeEl');
        }
        if (kind == 'nonWidget') {
          h.addPlain('plainA', containsActive: true);
        } else {
          h.addWidget('widgetA', containsActive: kind != 'noActive');
        }
        final List<Object?> args = switch (kind) {
          'dryRun' => <Object?>[const _DryRunArg(true)],
          'dryRunFalse' => <Object?>[const _DryRunArg(false)],
          'nullArg' => <Object?>[null],
          _ => const <Object?>[],
        };
        final Object? result = cmd.SwitchSide().runEditorCommand(
          h.accessor,
          Object(),
          args,
        );
        expect(h.tokens, equals(_truthList(truth['tokens'])));
        expect(h.activeCalls, truth['activeCalls']);
        expect(h.listCalls, truth['listCalls']);
        expect(h.containsCalls, equals(_truthList(truth['containsCalls'])));
        expect(h.events, equals(_truthList(truth['events'])));
        expect(_stable(result), truth['result']);
      });
    }
  });

  group('diff_editor/commands.ts simple editor actions', () {
    final Map<String, dynamic> actions = _truthMap(_truth['simpleActions']);
    for (final String name in actions.keys) {
      final Map<String, dynamic> kinds = _truthMap(actions[name]);
      for (final String kind in kinds.keys) {
        test('$name $kind', () {
          final Map<String, dynamic> truth = _truthMap(kinds[kind]);
          final _Harness h = _Harness();
          if (kind != 'noActive') {
            h.activeElement = const _Labeled('activeEl');
          }
          if (kind == 'nonWidget') {
            h.addPlain('plainA', containsActive: true);
          } else {
            h.addWidget('widgetA', containsActive: kind != 'noActive');
          }
          final cmd.EditorAction2 action = switch (name) {
            'ExitCompareMove' => cmd.ExitCompareMove(),
            'CollapseAllUnchangedRegions' =>
              cmd.CollapseAllUnchangedRegions(),
            _ => cmd.ShowAllUnchangedRegions(),
          };
          action.runEditorCommand(h.accessor, Object());
          expect(h.tokens, equals(_truthList(truth['tokens'])));
          expect(h.activeCalls, truth['activeCalls']);
          expect(h.events, equals(_truthList(truth['events'])));
        });
      }
    }
  });

  group('diff_editor/commands.ts RevertHunkOrSelection', () {
    final Map<String, dynamic> scenarios = _truthMap(_truth['revert']);
    for (final String kind in scenarios.keys) {
      test('RevertHunkOrSelection $kind', () {
        final Map<String, dynamic> truth = _truthMap(scenarios[kind]);
        final _Harness h = _Harness();
        h.activeElement = const _Labeled('activeEl');
        final _CodeEditor original =
            _CodeEditor(h, 'origEditor', 'in://original');
        final _CodeEditor modified =
            _CodeEditor(h, 'modEditor', 'in://modified');
        if (kind == 'nonWidgetCursor') {
          h.addPlain('plainA', containsActive: true);
        } else {
          h.addWidget(
            'widgetA',
            containsActive: true,
            original: original,
            modified: modified,
          );
        }
        final bool byToolbar = kind == 'innerChanges' ||
            kind == 'noInnerChanges' ||
            kind == 'noMatch';
        final _ToolbarArg arg = _ToolbarArg(
          const _Uri('argOriginal', 'in://original'),
          const _Uri('argModified', 'in://modified'),
          _Mapping(kind == 'noInnerChanges' ? null : <Object?>['ic1', 'ic2']),
        );
        if (kind == 'noMatch') {
          h.editors.clear();
          h.addWidget(
            'otherWidget',
            original: _CodeEditor(h, 'otherOrig', 'in://otherOrig'),
            modified: _CodeEditor(h, 'otherMod', 'in://otherMod'),
          );
        }
        final Object? result = byToolbar
            ? cmd.RevertHunkOrSelection().run(h.accessor, <Object?>[arg])
            : cmd.RevertHunkOrSelection().run(h.accessor);
        expect(h.tokens, equals(_truthList(truth['tokens'])));
        expect(h.activeCalls, truth['activeCalls']);
        expect(h.listCalls, truth['listCalls']);
        expect(h.modelCalls, equals(_truthList(truth['modelCalls'])));
        expect(h.events, equals(_truthList(truth['events'])));
        expect(_stable(result), truth['result']);
      });
    }
  });

  group('diff_editor/commands.ts accessible diff viewer actions', () {
    final Map<String, dynamic> actions = _truthMap(_truth['accessible']);
    for (final String kind in actions.keys) {
      final Map<String, dynamic> variants = _truthMap(actions[kind]);
      for (final String variant in variants.keys) {
        test('AccessibleDiffViewer$kind $variant', () {
          final Map<String, dynamic> truth = _truthMap(variants[variant]);
          final _Harness h = _Harness();
          if (variant != 'noActive') {
            h.activeElement = const _Labeled('activeEl');
          }
          if (variant == 'nonWidget') {
            h.addPlain('plainA', containsActive: true);
          } else {
            h.addWidget('widgetA', containsActive: variant != 'noActive');
          }
          if (kind == 'next') {
            cmd.AccessibleDiffViewerNext().run(h.accessor);
          } else {
            cmd.AccessibleDiffViewerPrev().run(h.accessor);
          }
          expect(h.tokens, equals(_truthList(truth['tokens'])));
          expect(h.activeCalls, truth['activeCalls']);
          expect(h.events, equals(_truthList(truth['events'])));
        });
      }
    }
  });

  group('diff_editor/commands.ts helper functions', () {
    test('findDiffEditor matches by uri strings', () {
      final Map<String, dynamic> scenarios =
          _truthMap(_truth['findDiffEditor']);
      for (final String kind in scenarios.keys) {
        final Map<String, dynamic> truth = _truthMap(scenarios[kind]);
        final _Harness h = _Harness();
        final _CodeEditor o1 = _CodeEditor(h, 'orig1', 'in://orig1');
        final _CodeEditor m1 = _CodeEditor(h, 'mod1', 'in://mod1');
        final _CodeEditor o2 = _CodeEditor(h, 'orig2', 'in://orig2');
        final _CodeEditor m2 = _CodeEditor(h, 'mod2', 'in://mod2');
        h.addWidget('ed1', original: o1, modified: m1);
        h.addWidget(
          'ed2',
          original: kind == 'missingModel'
              ? _CodeEditor(h, 'origX', null)
              : o2,
          modified: m2,
        );
        final Object? found = cmd.findDiffEditor(
          h.accessor,
          _Uri('argOrig', kind == 'noMatch' ? 'in://missingOrig' : 'in://orig2'),
          _Uri('argMod', kind == 'noMatch' ? 'in://missingMod' : 'in://mod2'),
        );
        expect(h.tokens, equals(_truthList(truth['tokens'])), reason: kind);
        expect(h.listCalls, truth['listCalls'], reason: kind);
        expect(h.modelCalls, equals(_truthList(truth['modelCalls'])),
            reason: kind);
        expect(_stable(found), truth['result'], reason: kind);
      }
    });

    test('findFocusedDiffEditor uses active element containment', () {
      final Map<String, dynamic> scenarios =
          _truthMap(_truth['findFocusedDiffEditor']);
      for (final String kind in scenarios.keys) {
        final Map<String, dynamic> truth = _truthMap(scenarios[kind]);
        final _Harness h = _Harness();
        if (kind != 'noActive') {
          h.activeElement = const _Labeled('activeEl');
        }
        h.addWidget('ed1', containsActive: false);
        h.addWidget('ed2', containsActive: kind == 'matchSecond');
        final Object? found = cmd.findFocusedDiffEditor(h.accessor);
        expect(h.tokens, equals(_truthList(truth['tokens'])), reason: kind);
        expect(h.activeCalls, truth['activeCalls'], reason: kind);
        expect(h.listCalls, truth['listCalls'], reason: kind);
        expect(h.containsCalls, equals(_truthList(truth['containsCalls'])),
            reason: kind);
        expect(_stable(found), truth['result'], reason: kind);
      }
    });

    test('findDiffEditorContainingCodeEditor checks inDiffEditor and identity',
        () {
      final Map<String, dynamic> scenarios =
          _truthMap(_truth['findDiffEditorContainingCodeEditor']);
      for (final String kind in scenarios.keys) {
        final Map<String, dynamic> truth = _truthMap(scenarios[kind]);
        final _Harness h = _Harness();
        final bool inDiff = kind != 'notInDiffEditor';
        final _CodeEditor probe =
            _CodeEditor(h, 'probeEditor', 'in://probe', inDiff);
        h.addWidget(
          'widgetA',
          original: kind == 'originalEditor'
              ? probe
              : _CodeEditor(h, 'origA', 'in://origA'),
          modified: kind == 'modifiedEditor'
              ? probe
              : _CodeEditor(h, 'modA', 'in://modA'),
        );
        h.addPlain('plainA');
        final Object? found =
            cmd.findDiffEditorContainingCodeEditor(h.accessor, probe);
        expect(h.tokens, equals(_truthList(truth['tokens'])), reason: kind);
        expect(h.getOptionCalls, equals(_truthList(truth['getOptionCalls'])),
            reason: kind);
        expect(
            (h.getOptionCalls.first as List<Object?>).last,
            inDiff && kind != 'notInDiffEditor' ? EditorOption.inDiffEditor : 70,
            reason: kind);
        expect(h.listCalls, truth['listCalls'], reason: kind);
        expect(_stable(found), truth['result'], reason: kind);
      }
    });
  });
}
