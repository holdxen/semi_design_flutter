// Read-only code viewer demos.
//
// Each demo is a `SemiCodeView` with a different configuration, matching the way
// the other Semi pages present variants: a `Column` of labelled sections inside a
// scrollable body.

import 'dart:convert';

import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/semi_design_flutter.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/editor_view.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textmate/textmate.dart';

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


/// Built at runtime because the long run is generated.
final String _longLinesSample = '''A very long line to exercise horizontal scrolling — this sentence keeps going well past any reasonable viewport width, because the read-only viewer must not soft-wrap by default; it clips and lets the user scroll horizontally instead.

Short line above and below.

${'x' * 400}
''';

/// How many lines the "large document" demo renders.
///
/// Sized so scrolling is unmistakably virtualised — 20,000 lines would be ~1.3MB of text and
/// several million layout operations if every row were built.
const int _largeDocumentLineCount = 5000;

/// A generated document of [_largeDocumentLineCount] lines.
///
/// Generated rather than pasted so the file stays readable, and `late final` so it is built
/// on first use: a `const` literal of this size would be inlined into the binary.
final String _largeDocument = () {
  final StringBuffer sb = StringBuffer();
  for (int i = 1; i <= _largeDocumentLineCount; i++) {
    // A rotating shape so the text is not one repeated line: the eye needs landmarks when
    // scrolling to tell that rows are actually being recycled.
    switch (i % 7) {
      case 1:
        sb.writeln('// section $i');
      case 2:
        sb.writeln('final int value$i = $i * 3;');
      case 3:
        sb.writeln('void handler$i(int input) {');
      case 4:
        sb.writeln('  if (input > $i) return;');
      case 5:
        sb.writeln("  print('line \$i of $_largeDocumentLineCount');");
      case 6:
        sb.writeln('}');
      default:
        sb.writeln('//  \u2500\u2500 divider \u2500\u2500');
    }
  }
  return sb.toString();
}();

/// A minimal, self-contained JSON grammar.
///
/// The real `json.json` fixture is 100KB and lives outside this repository, and an
/// example that cannot run without a checked-out copy of vscode-textmate would be a
/// poor example. This grammar covers what the sample below contains — strings,
/// numbers, booleans, punctuation — which is enough to show the pipeline working and
/// small enough to read.
const String _jsonGrammarJson = r'''
{
  "scopeName": "source.json",
  "patterns": [
    { "include": "#value" }
  ],
  "repository": {
    "value": {
      "patterns": [
        { "include": "#string" },
        { "include": "#number" },
        { "include": "#literal" },
        { "include": "#punctuation" }
      ]
    },
    "string": {
      "begin": "\"",
      "end": "\"",
      "name": "string.quoted.double.json",
      "patterns": [
        { "match": "\\.", "name": "constant.character.escape.json" }
      ]
    },
    "number": {
      "match": "-?(?:0|[1-9]\\d*)(?:\\.\\d+)?(?:[eE][+-]?\\d+)?",
      "name": "constant.numeric.json"
    },
    "literal": {
      "match": "\\b(?:true|false|null)\\b",
      "name": "constant.language.json"
    },
    "punctuation": {
      "match": "[{}\\[\\],:]",
      "name": "punctuation.separator.json"
    }
  }
}
''';

/// A theme with the same colours VS Code's Dark+ uses for these scopes.
const String _jsonThemeJson = r'''
{
  "settings": [
    { "settings": { "foreground": "#D4D4D4", "background": "#1E1E1E" } },
    { "scope": "string", "settings": { "foreground": "#CE9178" } },
    { "scope": "constant.numeric", "settings": { "foreground": "#B5CEA8" } },
    { "scope": "constant.language", "settings": { "foreground": "#569CD6" } },
    { "scope": "constant.character.escape", "settings": { "foreground": "#D7BA7D" } },
    { "scope": "punctuation", "settings": { "foreground": "#808080" } }
  ]
}
''';

const String _jsonSample = '''{
  "name": "semi-design-flutter",
  "version": 1,
  "private": true,
  "keywords": ["flutter", "ui", "design-system"],
  "nested": {
    "depth": 2,
    "ratio": 1.5,
    "enabled": false,
    "missing": null
  },
  "description": "A component library. Quotes \\" and escapes \\n work too."
}''';

class CodeViewPage extends StatefulWidget {
  const CodeViewPage({super.key});

  @override
  State<CodeViewPage> createState() => _CodeViewPageState();
}

class _CodeViewPageState extends State<CodeViewPage> {
  bool _dark = true;
  bool _showLineNumbers = true;
  bool _showIndentGuides = true;
  bool _syntaxHighlighting = true;
  bool _folded = false;

  /// Where the highlighter demo's caret is, in model coordinates.
  Position _caret = const Position(1, 1);

  /// Collapse the sample's nested object, the way clicking a fold arrow would.
  ///
  /// The line numbers are hard-coded because this demo has no folding provider: a real
  /// host derives them from indentation or a brace matcher and passes the regions in.
  /// The region is expressed as a plain list rather than through a tracked model because
  /// this page never edits, so there is nothing for tracking to protect.
  List<FoldingRegion> get _folds => _folded
      ? const <FoldingRegion>[
          FoldingRegion(startLine: 6, endLine: 11, isCollapsed: true),
        ]
      : const <FoldingRegion>[];

  /// Built once; compiling the grammar is the expensive part.
  ///
  /// A failure here is reported rather than thrown: an example page that crashes on
  /// a broken grammar teaches nothing, and the viewer still works without colour.
  late final TextMateCodeTheme? _jsonTheme = _buildJsonTheme();

  TextMateCodeTheme? _buildJsonTheme() {
    try {
      return TextMateCodeTheme.fromGrammar(
        rawGrammar: parseRawGrammar(_jsonGrammarJson, 'json.json'),
        rawTheme: jsonDecode(_jsonThemeJson) as RawTheme,
      );
    } catch (_) {
      return null;
    }
  }

  @override
  void initState() {
    super.initState();
    // Touch the lazy field so a compile failure surfaces during setup, not mid-frame.
    _jsonTheme;
  }

  @override
  void dispose() {
    _jsonTheme?.dispose();
    super.dispose();
  }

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
            title: 'Syntax highlighting',
            subtitle: _jsonTheme == null
                ? 'grammar failed to compile'
                : 'grammar + theme · folding · drag / shift+arrows / double-click '
                    'a word · caret ${_caret.lineNumber}:${_caret.column}',
            theme: theme,
            controls: <Widget>[
              _Toggle(
                label: 'Highlight',
                value: _syntaxHighlighting,
                onChanged: (bool v) => setState(() => _syntaxHighlighting = v),
                dark: _dark,
              ),
              _Toggle(
                label: 'Fold nested',
                value: _folded,
                onChanged: (bool v) => setState(() => _folded = v),
                dark: _dark,
              ),
            ],
            child: SizedBox(
              height: 320,
              child: _Frame(
                color: _dark ? const Color(0xFF333333) : const Color(0xFFE0E0E0),
                child: SemiCodeView(
                  text: _jsonSample,
                  languageId: 'json',
                  // When highlighting is on, the editor chrome follows the grammar
                  // theme's own background and foreground so the frame and the code
                  // agree. Off, it falls back to the page-level palette.
                  theme: _syntaxHighlighting && _jsonTheme != null
                      ? _jsonTheme.semiTheme
                      : theme,
                  highlighter: _syntaxHighlighting ? _jsonTheme?.highlighter : null,
                  folds: _folds,
                  initialCaret: _caret,
                  onCaretChanged: (Position p) => setState(() => _caret = p),
                ),
              ),
            ),
          ),
          const SizedBox(height: 32),
          _section(
            title: 'Large document',
            subtitle: '$_largeDocumentLineCount lines \u00b7 virtualised \u00b7 '
                'drag the scrollbar or use the wheel',
            theme: theme,
            child: SizedBox(
              height: 360,
              child: _Frame(
                color: _dark ? const Color(0xFF333333) : const Color(0xFFE0E0E0),
                child: SemiCodeView(
                  text: _largeDocument,
                  languageId: 'dart',
                  theme: theme,
                  showIndentGuides: false,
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
