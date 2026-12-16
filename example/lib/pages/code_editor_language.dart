// Language-feature demo: completion, hover, markers and signature help wired
// through the public `monaco_editor.dart` API. Useful as a live smoke test for
// the provider plumbing.
import 'package:flutter/widgets.dart';
import 'package:semi_design_flutter/monaco_editor.dart';

const String _sample = '''class Greeter {
  Greeter(this.name);

  final String name;

  String greet() => 'Hello, \$name';
}

void main() {
  print(Greeter('world').greet());
}
''';

class _KeywordsProvider implements CompletionProvider {
  @override
  Future<CompletionList?> provideCompletionItems(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const CompletionList(items: <CompletionItem>[
    CompletionItem(label: 'class', kind: CompletionItemKind.keyword),
    CompletionItem(label: 'final', kind: CompletionItemKind.keyword),
    CompletionItem(label: 'return', kind: CompletionItemKind.keyword),
    CompletionItem(label: 'Greeter', kind: CompletionItemKind.class_),
  ]);
}

class _GreeterHoverProvider implements HoverProvider {
  @override
  Future<MonacoHover?> provideHover(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const MonacoHover(contents: 'Greeter — demo hover provider');
}

class _GreeterSignatureProvider implements SignatureHelpProvider {
  @override
  Future<SignatureHelp?> provideSignatureHelp(
    Document model,
    Position position,
    CancellationToken token,
  ) async => const SignatureHelp(signatures: <SignatureInformation>[
    SignatureInformation(
      label: 'Greeter(String name)',
      parameters: <ParameterInformation>[
        ParameterInformation(label: 'String name'),
      ],
    ),
  ]);
}

class CodeEditorLanguagePage extends StatefulWidget {
  const CodeEditorLanguagePage({super.key});

  @override
  State<CodeEditorLanguagePage> createState() => _CodeEditorLanguagePageState();
}

class _CodeEditorLanguagePageState extends State<CodeEditorLanguagePage> {
  late final MonacoEditorController _controller;
  final CompletionService _completion = CompletionService();
  final HoverService _hover = HoverService();
  final SignatureHelpService _signature = SignatureHelpService();
  final MarkerService _markers = MarkerService();
  String _status = '输入以触发补全；悬停查看 hover；Ctrl+Space 手动触发';

  @override
  void initState() {
    super.initState();
    _controller = MonacoEditorController(text: _sample, languageId: 'dart');
    _completion.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _KeywordsProvider(),
    );
    _hover.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _GreeterHoverProvider(),
    );
    _signature.registry.register(
      selector: const LanguageSelector.language('dart'),
      provider: _GreeterSignatureProvider(),
    );
    _markers.setMarkers(_controller.model, 'demo', <MarkerData>[
      MarkerData(
        range: Range(2, 1, 2, 5),
        severity: MarkerSeverity.warning,
        message: 'demo marker',
      ),
    ]);
  }

  @override
  void dispose() {
    _markers.dispose();
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final SemiCodeTheme theme = SemiCodeTheme.vs;
    return ColoredBox(
      color: theme.colors.background,
      child: ListView(
        padding: const EdgeInsets.all(24),
        children: <Widget>[
          Text(
            'SemiCodeEditor（语言服务 demo）',
            style: TextStyle(color: theme.colors.foreground, fontSize: 16),
          ),
          const SizedBox(height: 8),
          Text(
            _status,
            style: TextStyle(
              color: theme.colors.foreground.withValues(alpha: 0.65),
              fontSize: 12,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            height: 460,
            decoration: BoxDecoration(
              border: Border.all(
                color: theme.colors.foreground.withValues(alpha: 0.15),
              ),
            ),
            child: SemiCodeEditor(
              controller: _controller,
              theme: theme,
              completionService: _completion,
              hoverService: _hover,
              signatureHelpService: _signature,
              markers: _markers,
              onChanged: (String value) {
                setState(() => _status = '文本长度 ${value.length}');
              },
            ),
          ),
        ],
      ),
    );
  }
}
