// Read-only code viewer demos.
//
// Each demo is a `SemiCodeView` with a different configuration, matching the way
// the other Semi pages present variants: a `Column` of labelled sections inside a
// scrollable body.

import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/editor_view/editor_view.dart';

const String _dartSample = '''import 'dart:async';

/// A minimal service locator.
///
/// Registered instances are created eagerly; lookups are a map read.
class Registry {
  Registry();

  final Map<Type, Object> _instances = <Type, Object>{};

  /// Registers [instance] under its runtime type.
  void register<T extends Object>(T instance) {
    _instances[T] = instance;
  }

  /// Returns the instance registered for [T], or null.
  T? maybeFind<T extends Object>() {
    final Object? found = _instances[T];
    return found is T ? found : null;
  }

  /// Returns the instance for [T], throwing when absent.
  T find<T extends Object>() {
    final T? instance = maybeFind<T>();
    if (instance == null) {
      throw StateError('No instance registered for \$T');
    }
    return instance;
  }

  /// Drops every registration. Tests use this between cases.
  void clear() => _instances.clear();
}

Future<void> main() async {
  final Registry registry = Registry()
    ..register<Registry>(Registry());

  final StringBuffer report = StringBuffer();
  for (int i = 0; i < 5; i++) {
    report.writeln('line \$i: \${registry.maybeFind<Registry>() != null}');
  }
  print(report);
}
''';

const String _jsonSample = '''{
  "name": "semi-design-flutter",
  "version": "0.0.1",
  "private": true,
  "scripts": {
    "test": "flutter test test/",
    "analyze": "dart analyze lib test"
  },
  "keywords": [
    "flutter",
    "design-system",
    "code-editor"
  ]
}
''';

/// Built at runtime because the long run is generated.
final String _longLinesSample = '''A very long line to exercise horizontal scrolling — this sentence keeps going well past any reasonable viewport width, because the read-only viewer must not soft-wrap by default; it clips and lets the user scroll horizontally instead.

Short line above and below.

${'x' * 400}
''';

class CodeViewPage extends StatefulWidget {
  const CodeViewPage({super.key});

  @override
  State<CodeViewPage> createState() => _CodeViewPageState();
}

class _CodeViewPageState extends State<CodeViewPage> {
  bool _dark = true;
  bool _showLineNumbers = true;
  bool _showIndentGuides = true;

  @override
  Widget build(BuildContext context) {
    final SemiCodeTheme theme = _dark ? SemiCodeTheme.dark : SemiCodeTheme.light;

    return ColoredBox(
      color: _dark ? const Color(0xFF1E1E1E) : const Color(0xFFFFFFFF),
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          _section(
            title: 'Read-only code view',
            subtitle: _dark ? 'SemiCodeTheme.dark' : 'SemiCodeTheme.light',
            theme: theme,
            controls: <Widget>[
              _Toggle(
                label: 'Dark',
                value: _dark,
                onChanged: (bool v) => setState(() => _dark = v),
                dark: _dark,
              ),
              _Toggle(
                label: 'Line numbers',
                value: _showLineNumbers,
                onChanged: (bool v) => setState(() => _showLineNumbers = v),
                dark: _dark,
              ),
              _Toggle(
                label: 'Indent guides',
                value: _showIndentGuides,
                onChanged: (bool v) => setState(() => _showIndentGuides = v),
                dark: _dark,
              ),
            ],
            child: SizedBox(
              height: 420,
              child: _Frame(
                color: _dark ? const Color(0xFF333333) : const Color(0xFFE0E0E0),
                child: SemiCodeView(
                  text: _dartSample,
                  languageId: 'dart',
                  theme: theme,
                  showLineNumbers: _showLineNumbers,
                  showIndentGuides: _showIndentGuides,
                ),
              ),
            ),
          ),
          const SizedBox(height: 32),
          _section(
            title: 'JSON',
            subtitle: 'languageId: json — tokenization arrives with the next phase',
            theme: theme,
            child: SizedBox(
              height: 260,
              child: _Frame(
                color: _dark ? const Color(0xFF333333) : const Color(0xFFE0E0E0),
                child: SemiCodeView(
                  text: _jsonSample,
                  languageId: 'json',
                  theme: theme,
                ),
              ),
            ),
          ),
          const SizedBox(height: 32),
          _section(
            title: 'Long lines scroll horizontally',
            subtitle: 'no soft wrap; the row clips and the viewport scrolls',
            theme: theme,
            child: SizedBox(
              height: 200,
              child: _Frame(
                color: _dark ? const Color(0xFF333333) : const Color(0xFFE0E0E0),
                child: SemiCodeView(
                  text: _longLinesSample,
                  languageId: 'markdown',
                  theme: theme,
                ),
              ),
            ),
          ),
          const SizedBox(height: 32),
          _section(
            title: 'No gutter, custom font size',
            subtitle: 'showLineNumbers: false, fontSize: 18',
            theme: theme,
            child: SizedBox(
              height: 160,
              child: _Frame(
                color: _dark ? const Color(0xFF333333) : const Color(0xFFE0E0E0),
                child: SemiCodeView(
                  text: 'const answer = 42;\nprint(answer);',
                  languageId: 'dart',
                  theme: theme,
                  fontSize: 18,
                  showLineNumbers: false,
                  showIndentGuides: false,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section({
    required String title,
    required String subtitle,
    required SemiCodeTheme theme,
    required Widget child,
    List<Widget> controls = const <Widget>[],
  }) {
    final Color fg =
        _dark ? const Color(0xFFE8E8E8) : const Color(0xFF1C1C1E);
    final Color muted =
        _dark ? const Color(0xFF9A9A9A) : const Color(0xFF6B6B6B);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(title, style: TextStyle(fontSize: 16, color: fg)),
        const SizedBox(height: 2),
        Text(subtitle, style: TextStyle(fontSize: 12, color: muted)),
        if (controls.isNotEmpty) ...<Widget>[
          const SizedBox(height: 12),
          Wrap(spacing: 16, runSpacing: 8, children: controls),
        ],
        const SizedBox(height: 12),
        child,
      ],
    );
  }
}

/// A small checkbox row; the example avoids Material so `flutter/widgets.dart` is
/// enough.
class _Toggle extends StatelessWidget {
  const _Toggle({
    required this.label,
    required this.value,
    required this.onChanged,
    required this.dark,
  });

  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final Color fg = dark ? const Color(0xFFE8E8E8) : const Color(0xFF1C1C1E);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => onChanged(!value),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Container(
            width: 16,
            height: 16,
            decoration: BoxDecoration(
              color: value ? const Color(0xFF0064FA) : const Color(0x00000000),
              border: Border.all(
                  color: value
                      ? const Color(0xFF0064FA)
                      : (dark ? const Color(0xFF6B6B6B) : const Color(0xFFC0C0C0))),
              borderRadius: BorderRadius.circular(3),
            ),
            child: value
                ? const Icon(IconData(0x2713, fontFamily: 'MaterialIcons'),
                    size: 12, color: Color(0xFFFFFFFF))
                : null,
          ),
          const SizedBox(width: 8),
          Text(label, style: TextStyle(fontSize: 13, color: fg)),
        ],
      ),
    );
  }
}

/// A one-pixel frame around a demo, so the editor's own edge is visible against
/// the page background.
class _Frame extends StatelessWidget {
  const _Frame({required this.color, required this.child});

  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: color),
        borderRadius: BorderRadius.circular(4),
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}
