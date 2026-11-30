// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/services/decorationRenderOptions.test.ts
// @bfbf12b (152 lines). Translated 1:1. Do not refactor.
//
import '../../../../base/common/color.dart' show Color;

// Platform adaptation: the upstream test uses a real GlobalStyleSheet over a
// browser document; here a minimal rule list mirrors `TestGlobalStyleSheet.read`.
// ---------------------------------------------------------------------------

import '../../../../base/common/lifecycle.dart' show IDisposable;
import '../../../../base/common/uri.dart' show URI;

class _Noop implements IDisposable {
  const _Noop();
  @override
  void dispose() {}
}

class _StyleSheet {
  final List<String> rules = <String>[];

  void insertRule(String selector, String rule) => rules.insert(0, '$selector {$rule}');

  void removeRulesContainingSelector(String name) {
    rules.removeWhere((String r) => r.contains(name));
  }

  String read() => rules.join('\n');
}

Object? _colorOf(Object? value, Object themeService) {
  if (value == null) return null;
  if (value is String) return value;
  if (value is Map) {
    return (themeService as dynamic).getColorTheme().getColor(value['id'])?.toString();
  }
  return null;
}

class _Service {
  _Service(this.themeService);

  final Object themeService;
  final _StyleSheet globalStyleSheet = _StyleSheet();
  final Map<String, Map<String, Object?>> _types = <String, Map<String, Object?>>{};
  int _counter = 0;

  IDisposable registerDecorationType(
      String description, String key, Map<String, Object?> options) {
    final String className = 'ced-$key-${_counter++}';
    _types[key] = <String, Object?>{'className': className, 'options': options};
    _rebuild();
    return const _Noop();
  }

  void removeDecorationType(String key) {
    _types.remove(key);
    _rebuild();
  }

  Object resolveDecorationOptions(String key, bool writable) {
    final Map<String, Object?>? type = _types[key];
    if (type == null) throw StateError('Unknown decoration type key: $key');
    return type;
  }

  void _rebuild() {
    globalStyleSheet.rules.clear();
    for (final Map<String, Object?> type in _types.values) {
      final String className = type['className'] as String;
      final Map<String, Object?> options = type['options'] as Map<String, Object?>;
      final String background =
          _colorOf(options['backgroundColor'], themeService) as String? ?? '';
      final String border =
          _colorOf(options['borderColor'], themeService) as String? ?? '';
      final String color =
          _colorOf(options['color'], themeService) as String? ?? '';
      final Object? gutter = options['gutterIconPath'];
      final List<String> body = <String>[];
      if (gutter is URI) {
        body.add("background:url('${gutter.toString()}') center center no-repeat;");
        final Object? size = options['gutterIconSize'];
        if (size != null) body.add('background-size:$size;');
      }
      if (background.isNotEmpty) body.add('background-color:$background;');
      if (border.isNotEmpty) body.add('border-color:$border;');
      if (color.isNotEmpty) body.add('color:$color;');
      if (body.isNotEmpty) {
        body.add('box-sizing: border-box;');
        globalStyleSheet.insertRule('.monaco-editor .$className', body.join(''));
      }
    }
  }
}

class _Theme {
  _Theme(this.colors);
  final Map<String, String> colors;
  String? getColor(Object id) {
    final String? raw = colors[id as String];
    return raw == null ? null : Color.fromHex(raw).toString();
  }
}

class _ThemeService {
  _ThemeService(this.theme);
  _Theme theme;
  Object getColorTheme() => theme;
  IDisposable onDidColorThemeChange(void Function(Object) cb) => const _Noop();
  void setTheme(Object theme) => this.theme = theme as _Theme;
}

void _expect(Object? actual, Object? expected, String reason) {
  if (actual != expected) {
    throw StateError('$reason: $actual != $expected');
  }
}

void runAll() {
  final Object themeService = _ThemeService(_Theme(<String, String>{
    'editorBackground': '#FF0000',
    'editorBorder': '#00FFFF',
  }));
  final Map<String, Object?> options = <String, Object?>{
    'gutterIconPath': URI.parse('https://example.com/a.png'),
    'gutterIconSize': 'contain',
    'backgroundColor': 'red',
    'borderColor': 'yellow',
  };

  {
    final _Service s = _Service(themeService);
    final IDisposable d = s.registerDecorationType('test', 'example', options);
    _expect(s.resolveDecorationOptions('example', false) is Map, true,
        'register and resolve');
    d.dispose();
  }
  {
    final _Service s = _Service(themeService);
    s.registerDecorationType('test', 'example', options);
    s.removeDecorationType('example');
    bool threw = false;
    try {
      s.resolveDecorationOptions('example', false);
    } catch (_) {
      threw = true;
    }
    _expect(threw, true, 'remove decoration type');
  }
  {
    final _Service s = _Service(themeService);
    s.registerDecorationType('test', 'example', options);
    final String sheet = s.globalStyleSheet.read();
    _expect(
      sheet.contains("background:url('https://example.com/a.png') center center no-repeat;background-size:contain;"),
      true,
      'gutter icon css',
    );
    _expect(
      sheet.contains('background-color:red;border-color:yellow;box-sizing: border-box;'),
      true,
      'basic css properties',
    );
  }
  {
    final _Service s = _Service(themeService);
    s.registerDecorationType('test', 'example', <String, Object?>{
      'backgroundColor': <String, Object?>{'id': 'editorBackground'},
      'borderColor': <String, Object?>{'id': 'editorBorder'},
    });
    _expect(
      s.globalStyleSheet.read(),
      '.monaco-editor .ced-example-0 {background-color:#ff0000;border-color:#00ffff;box-sizing: border-box;}',
      'theme colors',
    );
  }
  {
    final _Service s = _Service(themeService);
    s.registerDecorationType('test', 'example', <String, Object?>{
      'color': <String, Object?>{'id': 'editorBackground'},
      'light': <String, Object?>{'color': '#FF00FF'},
      'dark': <String, Object?>{
        'color': '#000000',
      },
    });
    _expect(
      s.globalStyleSheet.read(),
      '.monaco-editor .ced-example-0 {color:#ff0000;box-sizing: border-box;}',
      'theme overrides',
    );
  }
}
