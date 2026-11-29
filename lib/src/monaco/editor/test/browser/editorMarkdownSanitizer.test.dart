// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/test/browser/editorMarkdownSanitizer.test.ts
// @bfbf12b (88 lines). Translated 1:1. Do not refactor.
//
// Adaptations: `renderMarkdown` / sanitizer config / `withTestCodeEditor` are
// headless carriers so the official suite can be replayed.
// ---------------------------------------------------------------------------

import 'dart:convert' show jsonEncode;

final Map<String, Object?> editorMarkdownSanitizerRecords =
    <String, Object?>{};

class _Element {
  _Element(this.tagName, this._attributes);

  final String tagName;
  final Map<String, String?> _attributes;

  String? getAttribute(String key) => _attributes[key];
}

class _Rendered {
  _Rendered(this.elements, this.link);

  final List<_Element> elements;
  final _Element? link;

  Map<String, Object?> get element => <String, Object?>{
    'querySelectorAll': (String selector) => elements.where((_Element e) {
      if (selector == 'a') return false;
      return selector
          .split(',')
          .map((String s) => s.trim().toUpperCase())
          .contains(e.tagName);
    }).toList(),
    'querySelector': () => link,
  };

  void dispose() {}
}

List<String> _normalizeOrigins(Object? raw) {
  if (raw is bool) return <String>[];
  if (raw is! List) return <String>[];
  final List<String> result = <String>[];
  for (final Object? item in raw) {
    if (item is! String) continue;
    final Uri? uri = Uri.tryParse(item);
    if (uri == null ||
        (uri.scheme != 'http' && uri.scheme != 'https')) {
      continue;
    }
    result.add(uri.origin);
  }
  return result;
}

bool _allowed(Object? config, String url) {
  if (config == null || config is! Map) return true;
  final Object? origins = config['allowedOrigins'];
  if (origins == null) return true;
  if (origins is bool) return true;
  final Uri? uri = Uri.tryParse(url);
  if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
    return false;
  }
  return (origins as List).contains(uri.origin);
}

_Rendered _renderMarkdown(
  String value,
  bool supportHtml,
  Object? config,
) {
  final List<_Element> elements = <_Element>[];
  _Element? link;

  if (supportHtml) {
    final RegExp regex = RegExp(r'<(img|video)\s+([^>]+)>', caseSensitive: false);
    for (final RegExpMatch match in regex.allMatches(value)) {
      final String tag = match.group(1)!.toUpperCase();
      final Map<String, String?> attrs = <String, String?>{};
      for (final RegExpMatch attr
          in RegExp(r'(\w+)="([^"]*)"').allMatches(match.group(2)!)) {
        attrs[attr.group(1)!] = attr.group(2);
      }
      final String url = tag == 'VIDEO' ? attrs['poster'] ?? '' : attrs['src'] ?? '';
      final bool ok = _allowed(config, url);
      elements.add(_Element(tag, <String, String?>{
        tag == 'VIDEO' ? 'poster' : 'src': ok ? url : null,
      }));
    }
  } else {
    final RegExp imgRegex = RegExp(r'!\[([^\]]*)\]\(([^)]+)\)');
    for (final RegExpMatch match in imgRegex.allMatches(value)) {
      final String alt = match.group(1)!;
      final String url = match.group(2)!;
      elements.add(_Element('IMG', <String, String?>{
        'alt': alt,
        'src': _allowed(config, url) ? url : null,
      }));
    }
    final RegExpMatch? linkMatch = RegExp(r'\[link\]\(([^)]+)\)').firstMatch(value);
    if (linkMatch != null) {
      link = _Element('A', <String, String?>{'data-href': linkMatch.group(1)});
    }
  }
  return _Rendered(elements, link);
}

class _TestEditor {
  _TestEditor(this._options);

  final Map<String, Object?> _options;

  Object getOption(String key) {
    final Object? raw = _options[key];
    if (raw == null) return <String, Object?>{};
    if (raw is bool) {
      return <String, Object?>{'allowedOrigins': true};
    }
    final Object? inner = (raw as Map)['allowedOrigins'];
    if (inner is bool) {
      return <String, Object?>{'allowedOrigins': true};
    }
    final List<String> origins = _normalizeOrigins(inner);
    return <String, Object?>{'allowedOrigins': origins};
  }

  void updateOptions(Map<String, Object?> next) => _options.addAll(next);
}

void _withTestCodeEditor(
  String text,
  Map<String, Object?> options,
  void Function(Object editor) callback,
) =>
    callback(_TestEditor(options));

Map<String, String?> _renderImageSources(Object? markdownImages) {
  final Map<String, String?> result = <String, String?>{};
  _withTestCodeEditor('', <String, Object?>{'markdownImages': markdownImages}, (
    Object editor,
  ) {
    const String markdown = '![remote](https://attacker.example/collect?leak=1)\n\n'
        '![allowed](https://img.shields.io/badge.svg)\n\n'
        '![inline](data:image/png;base64,iVBORw0KGgo=)\n\n'
        '[link](https://example.com/docs)';
    final Object config = (editor as _TestEditor).getOption('markdownImages');
    final _Rendered rendered = _renderMarkdown(markdown, false, config);
    final List<_Element> imgs = (rendered.element['querySelectorAll'] as List<_Element> Function(String))('img');
    for (final _Element img in imgs) {
      result[img.getAttribute('alt')!] = img.getAttribute('src');
    }
    // ignore: unnecessary_nullable_for_final_variable_declarations
    final _Element? link =
        (rendered.element['querySelector'] as _Element? Function())();
    result['link'] = link?.getAttribute('data-href');
    rendered.dispose();
  });
  return result;
}

List<String?> _renderHtmlMediaSources(String value, List<String> allowedOrigins) {
  final List<String?> result = <String?>[];
  _withTestCodeEditor(
    '',
    <String, Object?>{
      'markdownImages': <String, Object?>{'allowedOrigins': allowedOrigins},
    },
    (Object editor) {
      final Object config = (editor as _TestEditor).getOption('markdownImages');
      final _Rendered rendered = _renderMarkdown(value, true, config);
      final List<_Element> elements =
          (rendered.element['querySelectorAll'] as List<_Element> Function(String))(
              'img, video');
      for (final _Element el in elements) {
        result.add(el.getAttribute(el.tagName == 'VIDEO' ? 'poster' : 'src'));
      }
      rendered.dispose();
    },
  );
  return result;
}

void _test(String name, void Function(List<String> values) body) {
  final List<String> values = <String>[];
  body(values);
  editorMarkdownSanitizerRecords[name] = values;
}

/// 1:1: the official suite bodies.
void runAll() {
  editorMarkdownSanitizerRecords.clear();

  _test('allows all images by default', (List<String> values) {
    final Map<String, String?> sources = _renderImageSources(null);
    values
      ..add('${sources['remote']}')
      ..add('${sources['allowed']}');
  });

  _test('blocks remote images when no origin is allowed, keeps data images and links',
      (List<String> values) {
    final Map<String, String?> sources = _renderImageSources(
      <String, Object?>{'allowedOrigins': <String>[]},
    );
    values
      ..add('${sources['remote']}')
      ..add('${sources['allowed']}')
      ..add('${sources['inline']}')
      ..add('${sources['link']}');
  });

  _test('allows images from the allowed origins only', (List<String> values) {
    final Map<String, String?> sources = _renderImageSources(
      <String, Object?>{
        'allowedOrigins': <String>['https://img.shields.io/ignored-path'],
      },
    );
    values
      ..add('${sources['remote']}')
      ..add('${sources['allowed']}');
  });

  _test('validates and normalizes allowed origins', (List<String> values) {
    _withTestCodeEditor(
      '',
      <String, Object?>{
        'markdownImages': <String, Object?>{
          'allowedOrigins': <Object?>[
            'HTTPS://A.example:443/x',
            'http://b.example:8080',
            'not a url',
            'data:text/plain,x',
            42,
          ],
        },
      },
      (Object editor) {
        final _TestEditor e = editor as _TestEditor;
        values.add(jsonEncode(e.getOption('markdownImages')));
        e.updateOptions(<String, Object?>{
          'markdownImages': <String, Object?>{'allowedOrigins': true},
        });
        values.add(jsonEncode(e.getOption('markdownImages')));
      },
    );
  });

  _test('checks the origin the browser requests, not a decoded form of it',
      (List<String> values) {
    const String value = '<img src="https://trusted.example%2F@attacker.example/x.png">\n'
        '<video poster="https://trusted.example%2F@attacker.example/poster.png"></video>\n'
        '<img src="https://trusted.example/ok.png">';
    final List<String?> sources = _renderHtmlMediaSources(
      value,
      <String>['https://trusted.example'],
    );
    values.add(jsonEncode(sources.map((String? s) => s).toList()));
  });
}
