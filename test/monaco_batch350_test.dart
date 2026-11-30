import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/base/common/lifecycle.dart'
    show IDisposable;
import 'package:semi_design_flutter/src/monaco/editor/browser/services/code_editor_service.dart'
    show ICodeEditorService;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/code_editor/code_editor_contributions.dart'
    show IEditorContributionDescriptionForCodeEditor;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/code_editor/code_editor_widget.dart'
    show
        ICodeEditorWidgetOptions,
        configureCodeEditorWidgetConfigurationForReplay,
        configureCodeEditorWidgetContributionsInitializerForReplay,
        configureCodeEditorWidgetCreateChildForReplay,
        configureCodeEditorWidgetCreateScopedForReplay,
        configureCodeEditorWidgetDragAndDropObserverForReplay,
        configureCodeEditorWidgetEditorIdForReplay,
        configureCodeEditorWidgetExtensionsRegistryForReplay;
import 'package:semi_design_flutter/src/monaco/editor/browser/widget/code_editor/embedded_code_editor_widget.dart'
    show EmbeddedCodeEditorWidget, getOuterEditor;
import 'package:semi_design_flutter/src/monaco/editor/common/config/editor_options.dart'
    show EditorOption;
import 'package:semi_design_flutter/src/monaco/platform/contextkey/common/contextkey.dart'
    show IContextKey, IContextKeyServiceType;
import 'package:semi_design_flutter/src/monaco/platform/instantiation/common/instantiation.dart'
    show IInstantiationServiceType, ServiceIdentifier, ServicesAccessor;

final Map<String, dynamic> _truth =
    jsonDecode(File('tool/ts2dart/batch350_truth.json').readAsStringSync())
        as Map<String, dynamic>;

List<Object?> _truthList(Object? value) => (value as List).cast<Object?>();
Map<String, dynamic> _truthMap(Object? value) =>
    (value as Map).cast<String, dynamic>();

abstract class _Labeled {
  String get label;
}

class _VoidDisposable implements IDisposable {
  const _VoidDisposable();
  @override
  void dispose() {}
}

class _Overflow implements _Labeled {
  const _Overflow(this.label);
  @override
  final String label;
}

class _MenuId implements _Labeled {
  const _MenuId(this.label);
  @override
  final String label;
}

class _Style {
  void setProperty(String name, String value) {}
}

class _DomNode {
  final _Style style = _Style();
}

class _ContextKey<T> implements IContextKey<T> {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _ContextKeyService implements IContextKeyServiceType, IDisposable {
  @override
  IContextKey<T> createKey<T>(String key, T? defaultValue) => _ContextKey<T>();

  @override
  void bufferChangeEvents(void Function() callback) => callback();

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Options {
  static const Map<int, Object?> _values = <int, Object?>{
    EditorOption.fontSize: 14,
    EditorOption.readOnly: false,
    EditorOption.dropIntoEditor: <String, Object?>{'enabled': true},
    EditorOption.tabFocusMode: false,
    EditorOption.inDiffEditor: false,
    EditorOption.columnSelection: false,
  };

  Object? get(int id) => _values[id];
}

class _Config implements IDisposable {
  final List<Map<String, Object?>> updates = <Map<String, Object?>>[];
  final _Options options = _Options();
  final bool isSimpleWidget = false;
  final Object contextMenuId = const _MenuId('EditorContext');

  Object onDidChange(void Function(Object) listener) => const _VoidDisposable();

  Map<String, Object?> getRawOptions() =>
      <String, Object?>{'fontSize': 14, 'readOnly': false};

  void updateOptions(Map<String, Object?> options) =>
      updates.add(_stable(options) as Map<String, Object?>);

  void observeContainer(Object? dimension) {}
  void setReservedHeight(int height) {}
  void setIsDominatedByLongLines(bool value) {}
  void setModelLineCount(int count) {}

  @override
  void dispose() {}
}

class _ChildService implements IDisposable, IInstantiationServiceType {
  const _ChildService();

  @override
  void dispose() {}

  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

class _Extensions {
  List<Object?> getEditorContributions() => <Object?>[];
  List<Object> getEditorActions() => <Object>[];
}

class _LanguageFeature {
  IDisposable onDidChange(void Function(Object) listener) =>
      const _VoidDisposable();
  bool has(Object model) => false;
  List<Object?> all(Object model) => <Object?>[];
}

class _LanguageFeatures {
  final Map<String, _LanguageFeature> _features =
      <String, _LanguageFeature>{};

  _LanguageFeatures() {
    for (final String name in <String>[
      'completionProvider',
      'codeActionProvider',
      'codeLensProvider',
      'definitionProvider',
      'declarationProvider',
      'implementationProvider',
      'typeDefinitionProvider',
      'hoverProvider',
      'documentHighlightProvider',
      'documentSymbolProvider',
      'referenceProvider',
      'renameProvider',
      'documentFormattingEditProvider',
      'documentRangeFormattingEditProvider',
      'signatureHelpProvider',
      'inlayHintsProvider',
    ]) {
      _features[name] = _LanguageFeature();
    }
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    final String name = invocation.memberName
        .toString()
        .replaceAll(RegExp(r'^Symbol\("|"\)$'), '');
    return _features[name];
  }
}

class _CodeEditorService {
  void willCreateCodeEditor() {}
  void addCodeEditor(Object editor) {}
  void removeCodeEditor(Object editor) {}
}

class _WidgetOptions implements ICodeEditorWidgetOptions {
  const _WidgetOptions();

  @override
  bool? get isSimpleWidget => false;

  @override
  List<IEditorContributionDescriptionForCodeEditor>? get contributions =>
      const <IEditorContributionDescriptionForCodeEditor>[];

  @override
  Object? get telemetryData => null;

  @override
  Object get contextMenuId => const _MenuId('widgetOptions');

  @override
  Map<String, Object?>? get contextKeyValues => null;
}

class _ParentEditor implements _Labeled {
  _ParentEditor(this.label, this.rawOptions);

  @override
  final String label;
  final Map<String, Object?> rawOptions;
  final List<void Function(Object?)> listeners =
      <void Function(Object?)>[];

  Map<String, Object?> getRawOptions() => rawOptions;

  Object getOverflowWidgetsDomNode() => const _Overflow('overflowNode');

  IDisposable onDidChangeConfiguration(void Function(Object?) listener) {
    listeners.add(listener);
    return const _VoidDisposable();
  }

  void fire(Object event) {
    for (final void Function(Object?) listener in listeners.toList()) {
      listener(event);
    }
  }
}

class _PlainEditor implements _Labeled {
  const _PlainEditor(this.label);
  @override
  final String label;
}

class _OuterService {
  _OuterService(this.h);

  final _Harness h;
  Object? focused;

  Object? getFocusedCodeEditor() {
    h.focusedCalls++;
    return focused;
  }
}

class _Accessor implements ServicesAccessor {
  _Accessor(this.h, this.service);

  final _Harness h;
  final _OuterService service;

  @override
  Object? get(ServiceIdentifier id) {
    if (identical(id, ICodeEditorService)) h.tokens.add('ICodeEditorService');
    return service;
  }
}

class _Harness {
  _Harness() {
    int counter = 0;
    configureCodeEditorWidgetEditorIdForReplay(() => ++counter);
    configureCodeEditorWidgetConfigurationForReplay(
      (bool simple, Object menuId, Map<String, Object?> options,
          Object accessibility) {
        menuIdLabel = _stable(menuId) as String;
        configOptions = _stable(options) as Map<String, Object?>;
        return config;
      },
    );
    configureCodeEditorWidgetCreateScopedForReplay(
      (Object service, Object element) => contextKeyService,
    );
    configureCodeEditorWidgetCreateChildForReplay(
      (Object service, Object scoped) => const _ChildService(),
    );
    configureCodeEditorWidgetExtensionsRegistryForReplay(() => extensions);
    configureCodeEditorWidgetContributionsInitializerForReplay(
      (dynamic contributions, dynamic editor, dynamic list,
          dynamic instantiationService) {},
    );
    configureCodeEditorWidgetDragAndDropObserverForReplay(
      (Object element, Map<String, Object?> handlers) =>
          const _VoidDisposable(),
    );
  }

  final _DomNode domElement = _DomNode();
  final _Config config = _Config();
  final _ContextKeyService contextKeyService = _ContextKeyService();
  final _Extensions extensions = _Extensions();
  final _CodeEditorService codeEditorService = _CodeEditorService();
  final _LanguageFeatures languageFeatures = _LanguageFeatures();

  Map<String, Object?>? configOptions;
  String? menuIdLabel;
  int focusedCalls = 0;
  final List<String> tokens = <String>[];

  EmbeddedCodeEditorWidget createEditor(
    _ParentEditor parent, {
    Map<String, Object?> options = const <String, Object?>{},
  }) {
    return EmbeddedCodeEditorWidget(
      domElement,
      options,
      const _WidgetOptions(),
      parent,
      instantiationService: Object(),
      codeEditorService: codeEditorService,
      commandService: Object(),
      contextKeyService: contextKeyService,
      themeService: Object(),
      notificationService: Object(),
      accessibilityService: Object(),
      languageConfigurationService: Object(),
      languageFeaturesService: languageFeatures,
      userInteractionService: Object(),
    );
  }
}

Object? _stable(Object? value) {
  if (value == null ||
      value is String ||
      value is num ||
      value is bool) {
    return value;
  }
  if (value is _Labeled) return value.label;
  if (value is ServiceIdentifier) return value.serviceId;
  if (value is Map) {
    final Map<String, Object?> result = <String, Object?>{};
    final List<String> keys = value.keys
        .map((Object? key) => key.toString())
        .toList()
      ..sort();
    for (final String key in keys) {
      result[key] = _stable(value[key]);
    }
    return result;
  }
  if (value is List) return value.map(_stable).toList();
  return value.toString();
}

void main() {
  group('embeddedCodeEditorWidget.ts 构造与父类选项', () {
    test('构造函数继承父类原始选项并注册配置监听', () {
      final _Harness h = _Harness();
      final _ParentEditor parent = _ParentEditor(
        'parentA',
        <String, Object?>{
          'fontSize': 14,
          'readOnly': false,
          'padding': <String, Object?>{'top': 2, 'bottom': 3},
        },
      );
      final EmbeddedCodeEditorWidget editor = h.createEditor(
        parent,
        options: <String, Object?>{
          'fontSize': 20,
          'padding': <String, Object?>{'top': 5, 'bottom': 7},
        },
      );
      final Map<String, Object?> superOptions = <String, Object?>{
        ...h.configOptions!,
        'overflowWidgetsDomNode': _stable(editor.getOverflowWidgetsDomNode()),
      };
      final Map<String, dynamic> truth = _truthMap(_truth['constructor']);

      expect(_stable(superOptions), equals(truth['superOptions']));
      expect(h.menuIdLabel, equals(truth['widgetOptions']));
      expect(h.config.updates, equals(_truthList(truth['updates'])));
      expect(parent.listeners.length, equals(truth['listeners']));
      expect(
        (editor.getParentEditor() as _ParentEditor).label,
        equals(truth['parent']),
      );
    });

    test('父类配置变更时依次应用原始选项和覆盖选项', () {
      final _Harness h = _Harness();
      final _ParentEditor parent = _ParentEditor(
        'parentB',
        <String, Object?>{
          'fontSize': 14,
          'readOnly': false,
          'padding': <String, Object?>{'top': 2, 'bottom': 3},
        },
      );
      h.createEditor(
        parent,
        options: <String, Object?>{
          'fontSize': 20,
          'padding': <String, Object?>{'top': 5, 'bottom': 7},
        },
      );
      h.config.updates.clear();
      parent.fire(<String, Object?>{'id': 1});

      final Map<String, dynamic> truth =
          _truthMap(_truth['parentConfigurationChange']);
      expect(h.config.updates, equals(_truthList(truth['updates'])));
    });
  });

  group('embeddedCodeEditorWidget.ts 选项覆盖与外部编辑器', () {
    test('updateOptions 深度合并覆盖选项', () {
      final _Harness h = _Harness();
      final _ParentEditor parent = _ParentEditor(
        'parentC',
        <String, Object?>{
          'fontSize': 14,
          'readOnly': false,
          'padding': <String, Object?>{'top': 2, 'bottom': 3},
        },
      );
      final EmbeddedCodeEditorWidget editor = h.createEditor(
        parent,
        options: <String, Object?>{
          'fontSize': 20,
          'padding': <String, Object?>{'top': 5, 'bottom': 7},
        },
      );
      h.config.updates.clear();
      editor.updateOptions(<String, Object?>{
        'padding': <String, Object?>{'top': 9},
      });
      editor.updateOptions(<String, Object?>{
        'readOnly': true,
        'padding': <String, Object?>{'bottom': 11},
        'lineHeight': 30,
      });

      final Map<String, dynamic> truth = _truthMap(_truth['updateOptions']);
      expect(h.config.updates, equals(_truthList(truth['updates'])));
    });

    test('getOuterEditor 返回空值、普通编辑器或内嵌编辑器的父编辑器', () {
      final _Harness h = _Harness();
      final _ParentEditor parent = _ParentEditor(
        'parentOuter',
        <String, Object?>{'fontSize': 14},
      );
      final EmbeddedCodeEditorWidget embedded = h.createEditor(
        parent,
        options: <String, Object?>{'fontSize': 20},
      );
      final _OuterService service = _OuterService(h);
      final _Accessor accessor = _Accessor(h, service);
      final List<Object?> values = <Object?>[];
      for (final Object? focused in <Object?>[
        null,
        const _PlainEditor('plain'),
        embedded,
      ]) {
        service.focused = focused;
        values.add(_stable(getOuterEditor(accessor)));
      }

      final Map<String, dynamic> truth =
          _truthMap(_truth['getOuterEditor']);
      expect(h.tokens, equals(_truthList(truth['tokens'])));
      expect(h.focusedCalls, equals(truth['focusedCalls']));
      expect(values, equals(_truthList(truth['values'])));
    });
  });
}
