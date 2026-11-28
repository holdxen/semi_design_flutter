// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/gpu/browser/gpuActions.ts (146 lines).
// Translated 1:1. Do not refactor.
// Adaptations: GPU services and browser APIs are injectable hooks/carriers.
// ---------------------------------------------------------------------------

dynamic Function(String id) gpuActionGetService = (String id) => null;
Object? Function() gpuActionGetAtlas = () => null;
Object Function() gpuActionGetDecorationStyleCache = () => 'cache';
num Function() gpuActionDevicePixelRatio = () => 2;
Object Function(List<Object?> args) gpuActionCreateRasterizer =
    (List<Object?> args) => <String, Object?>{'args': args};
String Function(String base, String name) gpuActionJoinPath =
    (String base, String name) => '$base/$name';
Object Function(Object bytes) gpuActionWrapBuffer =
    (Object bytes) => 'buffer(${(bytes as List).length})';

void Function(Object action) gpuActionRegister = (Object action) {};

/// 1:1: `DebugEditorGpuRendererAction`.
class DebugEditorGpuRendererAction {
  DebugEditorGpuRendererAction() {
    desc = <String, Object?>{
      'id': 'editor.action.debugEditorGpuRenderer',
      'label': 'Developer: Debug Editor GPU Renderer',
      'precondition': 'true',
    };
    gpuActionRegister(this);
  }

  late final Map<String, Object?> desc;

  Future<void> run(Object accessor, Object editor) async {
    final Object? instantiationService =
        gpuActionGetService('IInstantiationService');
    final Object? quickInputService = gpuActionGetService('IQuickInputService');
    final List<Object?> choices = <Object?>[
      <String, Object?>{'label': 'Log Texture Atlas Stats', 'id': 'logTextureAtlasStats'},
      <String, Object?>{'label': 'Save Texture Atlas', 'id': 'saveTextureAtlas'},
      <String, Object?>{'label': 'Draw Glyph', 'id': 'drawGlyph'},
    ];
    final Object? choice = await _callAsync(
        quickInputService, 'pick', <Object?>[choices, <String, Object?>{'canPickMany': false}]);
    if (choice == null) return;
    final String id = (choice as Map<String, Object?>)['id'] as String;
    switch (id) {
      case 'logTextureAtlasStats':
        await _invokeAsync(instantiationService, (Object a) {
          final Object? logService = gpuActionGetService('ILogService');
          final Object? atlas = gpuActionGetAtlas();
          if (atlas == null) {
            _call(logService, 'error', <Object?>['No texture atlas found']);
            return;
          }
          final Object statsValue = _call(atlas, 'getStats', const <Object?>[]) ?? '';
          final String stats = (statsValue as List<Object?>).join('\n\n');
          _call(logService, 'info', <Object?>['Texture atlas stats\n\n$stats']);
        });
        break;
      case 'saveTextureAtlas':
        await _invokeAsync(instantiationService, (Object a) async {
          final Object? workspace = gpuActionGetService('IWorkspaceContextService');
          final Object? fileService = gpuActionGetService('IFileService');
          final Object? workspaceValue = _call(workspace, 'getWorkspace', const <Object?>[]);
          final List<Object?> folders =
              ((workspaceValue as Map<String, Object?>)['folders'] as List<Object?>?) ??
                  <Object?>[];
          if (folders.isEmpty) return;
          final Object? atlas = gpuActionGetAtlas();
          final List<Object?> pages =
              ((atlas as Map<String, Object?>)['pages'] as List<Object?>?) ??
                  <Object?>[];
          for (int i = 0; i < pages.length; i++) {
            await _callAsync(fileService, 'writeFile', <Object?>[
              gpuActionJoinPath(
                  ((folders.first as Map<String, Object?>)['uri'] as String? ?? ''),
                  'textureAtlasPage${i}_actual.png'),
              gpuActionWrapBuffer(<int>[2]),
            ]);
          }
        });
        break;
      case 'drawGlyph':
        await _invokeAsync(instantiationService, (Object a) async {
          final Object? configuration = gpuActionGetService('IConfigurationService');
          final Object? fileService = gpuActionGetService('IFileService');
          final Object? workspace = gpuActionGetService('IWorkspaceContextService');
          final Object? workspaceValue = _call(workspace, 'getWorkspace', const <Object?>[]);
          final List<Object?> folders =
              ((workspaceValue as Map<String, Object?>)['folders'] as List<Object?>?) ??
                  <Object?>[];
          if (folders.isEmpty) return;
          final String fontFamily = _call(configuration, 'getValue', <Object?>['editor.fontFamily']) as String? ?? '';
          final num fontSize = (_call(configuration, 'getValue', <Object?>['editor.fontSize']) as num?) ?? 14;
          gpuActionCreateRasterizer(<Object?>[
            fontSize, fontFamily, gpuActionDevicePixelRatio(), gpuActionGetDecorationStyleCache(),
          ]);
          String? chars = await _callAsync(
              gpuActionGetService('IQuickInputService'),
              'input',
              <Object?>[<String, Object?>{'prompt': 'Enter a character to draw (prefix with 0x for code point))'}]) as String?;
          if (chars == null || chars.isEmpty) return;
          final int? codePoint = int.tryParse(chars.replaceFirst(RegExp(r'0x', caseSensitive: false), ''), radix: 16);
          if (codePoint != null) chars = String.fromCharCode(codePoint);
          await _callAsync(fileService, 'writeFile', <Object?>[
            gpuActionJoinPath(
                ((folders.first as Map<String, Object?>)['uri'] as String? ?? ''),
                'glyph_${chars}_0_${fontSize}px_${fontFamily.replaceAll(RegExp(r"[,\\\/\.\'\s]"), '_')}.png'),
            gpuActionWrapBuffer(<int>[9]),
          ]);
        });
        break;
    }
  }
}

Object? _call(Object? obj, String key, [List<Object?> args = const <Object?>[]]) {
  if (obj == null) return null;
  if (obj is Map && obj[key] is Function) return Function.apply(obj[key] as Function, args);
  try { return Function.apply((obj as dynamic).noSuchMethod as Function, args); } catch (_) { return null; }
}

Future<Object?> _callAsync(Object? obj, String key, [List<Object?> args = const <Object?>[]]) async {
  final Object? result = _call(obj, key, args);
  if (result is Future) return result;
  return result;
}

Future<void> _invokeAsync(Object? service, void Function(Object a) fn) async {
  if (service == null) return;
  await _callAsync(service, 'invokeFunction', <Object?>[fn]);
}
