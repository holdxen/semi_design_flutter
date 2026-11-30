// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/common/services/textResourceConfigurationService.test.ts
// @bfbf12b (330 lines). Translated 1:1. Do not refactor.
// ---------------------------------------------------------------------------

import '../../../../base/common/event.dart' show Emitter, Event;
import '../../../../base/common/uri.dart' show URI;
import '../../../../platform/configuration/common/configuration.dart'
    show
        ConfigurationTarget,
        IConfigurationChangeEvent,
        IConfigurationValue,
        IInspectValue;
import '../../../common/services/text_resource_configuration_service.dart'
    show
        ITextResourceConfigModel,
        ITextResourceConfigService,
        ITextResourceConfigModelService,
        ITextResourceConfigLanguageService,
        ResourceConfigOverrides,
        TextResourceConfigurationService;

class _Inspect implements IInspectValue<Object?> {
  _Inspect(this.value, [this.override]);

  Object? value;
  Object? override;
  List<Map<String, Object?>>? get overrides => null;
}

class _ConfigValue implements IConfigurationValue<Object?> {
  _ConfigValue(Map<String, Object?> raw) {
    void assign(String key, void Function(Object?) set) {
      final Object? entry = raw[key];
      if (entry is Map<String, Object?>) {
        set(entry['value']);
        _values[key] = _Inspect(entry['value'], entry['override']);
      }
    }

    assign('default', (v) => defaultValue = v);
    assign('userLocal', (v) => userLocalValue = v);
    assign('userRemote', (v) => userRemoteValue = v);
    assign('workspace', (v) => workspaceValue = v);
    assign('workspaceFolder', (v) => workspaceFolderValue = v);
    assign('memory', (v) => memoryValue = v);
    final Object? ids = raw['overrideIdentifiers'];
    if (ids is List) overrideIdentifiers = ids.cast<String>();
  }

  final Map<String, IInspectValue<Object?>> _values = <String, IInspectValue<Object?>>{};

  @override
  Object? defaultValue;
  @override
  Object? applicationValue;
  @override
  Object? userValue;
  @override
  Object? userLocalValue;
  @override
  Object? userRemoteValue;
  @override
  Object? workspaceValue;
  @override
  Object? workspaceFolderValue;
  @override
  Object? memoryValue;
  @override
  Object? policyValue;
  @override
  Object? get value => null;
  @override
  IInspectValue<Object?>? get default_ => _values['default'];
  @override
  IInspectValue<Object?>? get application => _values['application'];
  @override
  IInspectValue<Object?>? get user => _values['user'];
  @override
  IInspectValue<Object?>? get userLocal => _values['userLocal'];
  @override
  IInspectValue<Object?>? get userRemote => _values['userRemote'];
  @override
  IInspectValue<Object?>? get workspace => _values['workspace'];
  @override
  IInspectValue<Object?>? get workspaceFolder => _values['workspaceFolder'];
  @override
  IInspectValue<Object?>? get memory => _values['memory'];
  @override
  Map<String, Object?>? get policy => null;
  @override
  List<String>? overrideIdentifiers;
}

class _ConfigurationService implements ITextResourceConfigService {
  _ConfigurationService(this.value);

  final IConfigurationValue<Object?> value;
  final List<Object?> updateArgs = <Object?>[];
  final Emitter<Object> _changed = Emitter<Object>();

  Event<IConfigurationChangeEvent> get onDidChangeConfiguration =>
      _changed.event as dynamic;

  Object? getValue$2(Object overrides) => null;

  Object? getValue$3(String section, Object overrides) => null;

  IConfigurationValue<Object?> inspect(String key, [Object? overrides]) => value;

  Future<void> updateValue$5(
    String key,
    Object? value,
    Object overrides,
    int target,
  ) async {
    final ResourceConfigOverrides o = overrides as ResourceConfigOverrides;
    updateArgs.addAll(<Object?>[
      key,
      value,
      <String, Object?>{
        'resource': o.resource,
        'overrideIdentifier': o.overrideIdentifier,
      },
      target,
    ]);
  }
}

class _ModelService implements ITextResourceConfigModelService {
  @override
  ITextResourceConfigModel? getModel(URI resource) => null;
}

class _LanguageService implements ITextResourceConfigLanguageService {
  _LanguageService(this.language);
  final String? language;
  @override
  String? guessLanguageIdByFilepathOrFirstLine(URI resource) => language;
}

void _expect(Object? actual, Object? expected, String reason) {
  if (actual.toString() != expected.toString()) {
    throw StateError('$reason: $actual != $expected');
  }
}

Future<void> runAll() async {
  const String lang = 'a';
  final Map<String, Object?> v = <String, Object?>{'value': '1'};
  final Map<String, Object?> v2 = <String, Object?>{'value': '2'};
  final List<Map<String, Object?>> cases = <Map<String, Object?>>[
    <String, Object?>{'config': <String, Object?>{}, 'target': null, 'override': null},
    <String, Object?>{'config': <String, Object?>{}, 'target': ConfigurationTarget.USER_LOCAL, 'override': null},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': v2}, 'target': ConfigurationTarget.MEMORY, 'override': null},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': v2, 'workspaceFolder': v2}, 'target': ConfigurationTarget.WORKSPACE, 'override': null},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': v2}, 'target': ConfigurationTarget.USER, 'override': null},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': v2, 'workspaceFolder': <String, Object?>{'value': '2', 'override': '1'}, 'overrideIdentifiers': <String>[lang]}, 'target': ConfigurationTarget.WORKSPACE_FOLDER, 'override': lang},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': v2, 'workspaceFolder': v2}, 'target': ConfigurationTarget.WORKSPACE_FOLDER, 'override': null},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': v2, 'workspace': v2, 'workspaceFolder': <String, Object?>{'value': '2', 'override': '2'}, 'overrideIdentifiers': <String>[lang]}, 'target': ConfigurationTarget.WORKSPACE_FOLDER, 'override': lang},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': v2, 'workspace': v2}, 'target': ConfigurationTarget.WORKSPACE, 'override': null},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': v2, 'workspace': <String, Object?>{'value': '2', 'override': '2'}, 'overrideIdentifiers': <String>[lang]}, 'target': ConfigurationTarget.WORKSPACE, 'override': lang},
    <String, Object?>{'config': <String, Object?>{'default': <String, Object?>{'value': '1', 'override': '3'}, 'userLocal': v2, 'workspace': <String, Object?>{'value': '2', 'override': '2'}, 'workspaceFolder': v2, 'overrideIdentifiers': <String>[lang]}, 'target': ConfigurationTarget.WORKSPACE, 'override': lang},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': v2, 'userRemote': v2}, 'target': ConfigurationTarget.USER_REMOTE, 'override': null},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': v2, 'userRemote': <String, Object?>{'value': '2', 'override': '3'}, 'overrideIdentifiers': <String>[lang]}, 'target': ConfigurationTarget.USER_REMOTE, 'override': lang},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': v2, 'userRemote': <String, Object?>{'value': '2', 'override': '3'}, 'workspace': v2, 'overrideIdentifiers': <String>[lang]}, 'target': ConfigurationTarget.USER_REMOTE, 'override': lang},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': <String, Object?>{'value': '2', 'override': '1'}, 'userRemote': <String, Object?>{'value': '2', 'override': '3'}, 'workspace': v2, 'workspaceFolder': v2, 'overrideIdentifiers': <String>[lang]}, 'target': ConfigurationTarget.USER_REMOTE, 'override': lang},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': v2}, 'target': ConfigurationTarget.USER_LOCAL, 'override': null},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': <String, Object?>{'value': '2', 'override': '3'}, 'overrideIdentifiers': <String>[lang]}, 'target': ConfigurationTarget.USER_LOCAL, 'override': lang},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': <String, Object?>{'value': '2', 'override': '3'}, 'userRemote': v2, 'overrideIdentifiers': <String>[lang]}, 'target': ConfigurationTarget.USER_LOCAL, 'override': lang},
    <String, Object?>{'config': <String, Object?>{'default': v, 'userLocal': <String, Object?>{'value': '2', 'override': '3'}, 'workspace': v2, 'overrideIdentifiers': <String>[lang]}, 'target': ConfigurationTarget.USER_LOCAL, 'override': lang},
    <String, Object?>{'config': <String, Object?>{'default': <String, Object?>{'value': '1', 'override': '3'}, 'userLocal': <String, Object?>{'value': '2', 'override': '3'}, 'userRemote': v2, 'workspaceFolder': v2, 'overrideIdentifiers': <String>[lang]}, 'target': ConfigurationTarget.USER_LOCAL, 'override': lang},
    <String, Object?>{'config': <String, Object?>{'default': <String, Object?>{'value': '1', 'override': '3'}, 'userLocal': v2, 'overrideIdentifiers': <String>[lang]}, 'target': ConfigurationTarget.USER_LOCAL, 'override': lang},
    <String, Object?>{'config': <String, Object?>{'default': v}, 'target': ConfigurationTarget.USER_LOCAL, 'override': null},
  ];
  for (int i = 0; i < cases.length; i++) {
    final Map<String, Object?> c = cases[i];
    final _ConfigurationService configuration =
        _ConfigurationService(_ConfigValue(c['config'] as Map<String, Object?>));
    final TextResourceConfigurationService service = TextResourceConfigurationService(
      configuration,
      _ModelService(),
      _LanguageService(lang),
    );
    final URI resource = URI.file('someFile');
    await service.updateValue(resource, 'a', 'b', c['target'] as int?);
    _expect(
      configuration.updateArgs,
      <Object?>[
        'a',
        'b',
        <String, Object?>{
          'resource': resource,
          'overrideIdentifier': c['override'],
        },
        c['target'] ?? ConfigurationTarget.USER_LOCAL,
      ],
      'case $i',
    );
  }
}
