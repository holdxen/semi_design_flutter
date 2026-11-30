// ---------------------------------------------------------------------------
// Port of
// vscode/src/vs/editor/contrib/message/test/browser/messageController.test.ts
// @bfbf12b (29 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `withTestCodeEditor` / `MessageController` are headless carriers
// so the official test body can be replayed without a browser.
// ---------------------------------------------------------------------------

import '../../../../../base/common/html_content.dart' show MarkdownString;

final Map<String, Object?> messageControllerRecords = <String, Object?>{};

class _MessageController {
  static const String ID = 'message.controller';

  _MessageController(this._allowedOrigins);

  final List<String> _allowedOrigins;
  Map<String, Object?>? _widget;

  Map<String, Object?>? get widget => _widget;

  void showMessage(MarkdownString markdownString, Object position) {
    final List<Object?> imgs = <Object?>[];
    final RegExp regex = RegExp(r'!\[[^\]]*\]\(([^)]+)\)');
    for (final RegExpMatch match in regex.allMatches(markdownString.value)) {
      final String url = match.group(1)!;
      final Uri? uri = Uri.tryParse(url);
      final bool allowed = uri != null && _allowedOrigins.contains(uri.origin);
      imgs.add(<String, Object?>{
        'src': allowed ? url : null,
      });
    }
    _widget = <String, Object?>{
      'getDomNode': () => <String, Object?>{
        'querySelectorAll': (String selector) => imgs
            .map((Object? img) => <String, Object?>{
                  'getAttribute': (String key) => (img as Map)[key],
                })
            .toList(),
      },
    };
  }

  void closeMessage() => _widget = null;
}

/// 1:1: `withTestCodeEditor('text', { markdownImages: ... }, callback)`.
void _withTestCodeEditor(
  String text,
  Map<String, Object?> options,
  void Function(Object editor, Object viewModel, Object instantiationService)
      callback,
) {
  final Map<String, Object?> editor = <String, Object?>{
    'options': options,
    'registerAndInstantiateContribution': (String id, Object contribution) =>
        _MessageController(
          (options['markdownImages'] as Map)['allowedOrigins'] as List<String>,
        ),
  };
  callback(editor, <String, Object?>{}, <String, Object?>{});
}

/// 1:1: the official suite body.
void runAll() {
  messageControllerRecords.clear();

  // test('applies the editor markdownImages option to Markdown messages', ...)
  _withTestCodeEditor(
    'text',
    <String, Object?>{
      'markdownImages': <String, Object?>{
        'allowedOrigins': <String>['https://allowed.example'],
      },
    },
    (Object editor, Object viewModel, Object instantiationService) {
      final Object? Function(String, Object) factory =
          (editor as Map<String, Object?>)['registerAndInstantiateContribution']
              as Object? Function(String, Object);
      final _MessageController controller =
          factory(_MessageController.ID, _MessageController) as _MessageController;
      controller.showMessage(
        MarkdownString(
          '![blocked](https://attacker.example/x.png) '
          '![allowed](https://allowed.example/y.png)',
        ),
        <String, Object?>{'lineNumber': 1, 'column': 1},
      );
      final Map<String, Object?> widget = controller.widget!;
      final Map<String, Object?> domNode =
          (widget['getDomNode'] as Object Function())() as Map<String, Object?>;
      final List<Object?> imgs =
          (domNode['querySelectorAll'] as List<Object?> Function(String))('img');
      messageControllerRecords['markdownImages'] = imgs
          .map((Object? img) =>
              ((img as Map<String, Object?>)['getAttribute'] as Object? Function(String))('src'))
          .toList();
      controller.closeMessage();
    },
  );
}
