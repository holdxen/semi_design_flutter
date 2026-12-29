// Link activation in the markdown renderer.
//
// Expectations are derived from upstream, not from the port:
// - `src/vs/base/browser/markdownRenderer.ts:316-334`: when an `actionHandler`
//   is supplied, click/auxclick/keydown listeners call `activateLink`;
// - `activateLink` `:581-600`: reads `target.dataset['href']`, resolves it with
//   `mdStr.baseUri` when present, calls `options.actionHandler?.(href, mdStr)`;
// - `rewriteRenderedLinks` `:486-508`: `href` clears `data:href`/`javascript:`,
//   drops `command:` links unless `markdown.isTrusted` and drops
//   `command:(///)?_workbench.downloadResource`; allowed targets get
//   `data-href`;
// - `MarkdownRendererService.render` (`platform/markdown/browser/markdownRenderer.ts:62-72`):
//   the default action handler forwards the link to the opener with
//   `allowCommands: toAllowCommandsOption(isTrusted)`.
import 'package:flutter/gestures.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/monaco_markdown.dart';
import 'package:semi_design_flutter/src/monaco/language/markdown_string.dart';

const TextStyle _baseStyle = TextStyle(fontSize: 10, color: Color(0xFF202020));

TextSpan _parse(
  String source, {
  void Function(String href)? onLinkTap,
  List<GestureRecognizer>? recognizers,
  bool isTrusted = false,
  String? baseUri,
  bool supportHtml = false,
  bool supportThemeIcons = false,
}) => parseMonacoMarkdown(
  source,
  baseStyle: _baseStyle,
  isTrusted: isTrusted,
  baseUri: baseUri,
  supportHtml: supportHtml,
  supportThemeIcons: supportThemeIcons,
  onLinkTap: onLinkTap,
  linkRecognizers: recognizers,
) as TextSpan;

List<TextSpan> _tappableSpans(InlineSpan span) {
  final List<TextSpan> result = <TextSpan>[];
  void visit(InlineSpan s) {
    if (s is TextSpan) {
      if (s.recognizer != null) result.add(s);
      s.children?.forEach(visit);
    }
  }

  visit(span);
  return result;
}

void main() {
  test('default rendering keeps the href suffix (backward compatible)', () {
    // Existing markdown tests pin `label (href)` for the no-callback path.
    final TextSpan span = _parse('[label](https://example.com/page)');
    expect(span.toPlainText(), 'label (https://example.com/page)');
    expect(_tappableSpans(span), isEmpty);
  });

  test(
    'with onLinkTap the label is the whole link and href suffix is gone',
    () {
      // Upstream renders `<a ...>label</a>` (`markdownRenderer.ts:157`), no
      // href text.
      final List<GestureRecognizer> recognizers = <GestureRecognizer>[];
      String? got;
      final TextSpan span = _parse(
        'see [label](https://example.com/page) here',
        onLinkTap: (String href) => got = href,
        recognizers: recognizers,
      );
      expect(span.toPlainText(), 'see label here');
      expect(_tappableSpans(span), hasLength(1));
      expect(_tappableSpans(span).single.text, 'label');
      expect(
        _tappableSpans(span).single.style!.decoration,
        TextDecoration.underline,
      );
      (recognizers.single as TapGestureRecognizer).onTap!();
      expect(got, 'https://example.com/page');
      for (final GestureRecognizer r in recognizers) {
        r.dispose();
      }
    },
  );

  test('formatting inside the link label stays tappable', () {
    // Upstream the whole `<a>` element (including nested spans) is clickable.
    final List<GestureRecognizer> recognizers = <GestureRecognizer>[];
    final List<String> got = <String>[];
    final TextSpan span = _parse(
      '[**bold** and `code`](https://example.com/a) after',
      onLinkTap: got.add,
      recognizers: recognizers,
    );
    expect(span.toPlainText(), 'bold and code after');
    // `bold`, ` and ` and `code` are three text leaves under the link.
    expect(recognizers.length, 3, reason: 'one recognizer per text leaf');
    for (final GestureRecognizer r in recognizers) {
      (r as TapGestureRecognizer).onTap!();
    }
    expect(got, <String>[
      'https://example.com/a',
      'https://example.com/a',
      'https://example.com/a',
    ]);
    for (final GestureRecognizer r in recognizers) {
      r.dispose();
    }
  });

  test('bare http(s) autolinks are tappable too', () {
    final List<GestureRecognizer> recognizers = <GestureRecognizer>[];
    final List<String> got = <String>[];
    final TextSpan span = _parse(
      'go to https://example.com/x now',
      onLinkTap: got.add,
      recognizers: recognizers,
    );
    expect(span.toPlainText(), 'go to https://example.com/x now');
    (recognizers.single as TapGestureRecognizer).onTap!();
    expect(got, <String>['https://example.com/x']);
    for (final GestureRecognizer r in recognizers) {
      r.dispose();
    }
  });

  test('command links activate only with isTrusted', () {
    // `markdownRenderer.test.ts:655-672` + `activateLink`.
    final List<GestureRecognizer> untrusted = <GestureRecognizer>[];
    final List<String> got = <String>[];
    final TextSpan refused = _parse(
      '[run](command:workbench.action.foo)',
      onLinkTap: got.add,
      recognizers: untrusted,
    );
    expect(refused.toPlainText(), 'run');
    expect(untrusted, isEmpty);
    expect(got, isEmpty);

    final List<GestureRecognizer> trusted = <GestureRecognizer>[];
    _parse(
      '[run](command:workbench.action.foo)',
      onLinkTap: got.add,
      recognizers: trusted,
      isTrusted: true,
    );
    (trusted.single as TapGestureRecognizer).onTap!();
    expect(got, <String>['command:workbench.action.foo']);
    for (final GestureRecognizer r in trusted) {
      r.dispose();
    }
  });

  test('_workbench.downloadResource is dropped even when trusted', () {
    // `rewriteRenderedLinks` `:496` always drops this command link.
    final List<GestureRecognizer> recognizers = <GestureRecognizer>[];
    final TextSpan span = _parse(
      '[dl](command:_workbench.downloadResource) [dl2](command:///_workbench.downloadResource)',
      onLinkTap: (_) {},
      recognizers: recognizers,
      isTrusted: true,
    );
    expect(span.toPlainText(), 'dl dl2');
    expect(recognizers, isEmpty);
  });

  test('relative link targets resolve against baseUri on activation', () {
    // `activateLink` `:586-592`: `resolveWithBaseUri(URI.from(mdStr.baseUri), href)`;
    // `htmlContent.ts:306-317`: a base path ending in `/` keeps it, otherwise
    // the directory is used.
    final List<GestureRecognizer> recognizers = <GestureRecognizer>[];
    final List<String> got = <String>[];
    final TextSpan span = _parse(
      '[foo](./bar) [abs](https://other.example/z)',
      onLinkTap: got.add,
      recognizers: recognizers,
      baseUri: 'https://example.com/path/',
    );
    expect(span.toPlainText(), 'foo abs');
    for (final GestureRecognizer r in recognizers) {
      (r as TapGestureRecognizer).onTap!();
    }
    expect(got, <String>[
      'https://example.com/path/bar',
      'https://other.example/z',
    ]);
    final List<GestureRecognizer> dir = <GestureRecognizer>[];
    final List<String> dirGot = <String>[];
    _parse(
      '[foo](./bar)',
      onLinkTap: dirGot.add,
      recognizers: dir,
      baseUri: 'https://example.com/path/file.md',
    );
    (dir.single as TapGestureRecognizer).onTap!();
    expect(dirGot, <String>['https://example.com/path/bar']);
    for (final GestureRecognizer r in <GestureRecognizer>[
      ...recognizers,
      ...dir,
    ]) {
      r.dispose();
    }
  });

  test('unsupported schemes render the plain label without a recognizer', () {
    final List<GestureRecognizer> recognizers = <GestureRecognizer>[];
    final TextSpan span = _parse(
      '[js](javascript:alert(1)) [data](data:text/html,x)',
      onLinkTap: (_) {},
      recognizers: recognizers,
    );
    expect(span.toPlainText(), 'js data');
    expect(recognizers, isEmpty);
  });

  test('HTML anchors keep the same activation and scheme rules', () {
    final List<GestureRecognizer> recognizers = <GestureRecognizer>[];
    final List<String> got = <String>[];
    final TextSpan span = _parse(
      '<a href="https://example.com/">site</a> <a href="command:doFoo">cmd</a>',
      onLinkTap: got.add,
      recognizers: recognizers,
      supportHtml: true,
      isTrusted: true,
    );
    expect(span.toPlainText(), 'site cmd');
    for (final GestureRecognizer r in recognizers) {
      (r as TapGestureRecognizer).onTap!();
    }
    expect(got, <String>['https://example.com/', 'command:doFoo']);
    for (final GestureRecognizer r in recognizers) {
      r.dispose();
    }
  });

  test('theme-icon rewrite keeps the link recognizer on the label text', () {
    final List<GestureRecognizer> recognizers = <GestureRecognizer>[];
    final List<String> got = <String>[];
    final TextSpan span = _parse(
      r'[$(zap)-link](https://example.com/i)',
      onLinkTap: got.add,
      recognizers: recognizers,
      isTrusted: true,
      supportThemeIcons: true,
    );
    // The icon becomes a `WidgetSpan`; the surrounding label text stays in
    // tappable leaves (`-link` and an empty text leaf before the icon).
    expect(
      _tappableSpans(span).where((TextSpan s) => s.text == '-link'),
      hasLength(1),
    );
    for (final GestureRecognizer r in recognizers) {
      (r as TapGestureRecognizer).onTap!();
    }
    expect(got, isNotEmpty);
    expect(got.toSet(), <String>{'https://example.com/i'});
    for (final GestureRecognizer r in recognizers) {
      r.dispose();
    }
  });

  test('parseMonacoMarkdownString forwards onLinkTap with its flags', () {
    final List<GestureRecognizer> recognizers = <GestureRecognizer>[];
    final List<String> got = <String>[];
    final TextSpan span = parseMonacoMarkdownString(
      const MonacoMarkdownString(
        '[run](command:doFoo)',
        isTrusted: true,
        supportThemeIcons: true,
      ),
      baseStyle: _baseStyle,
      onLinkTap: got.add,
      linkRecognizers: recognizers,
    ) as TextSpan;
    expect(span.toPlainText(), 'run');
    (recognizers.single as TapGestureRecognizer).onTap!();
    expect(got, <String>['command:doFoo']);
    for (final GestureRecognizer r in recognizers) {
      r.dispose();
    }
  });
}
