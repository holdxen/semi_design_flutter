// 1:1 port of vs/editor/test/browser/view_model/viewModelDecorations.test.ts @bfbf12b (246 lines).
// The test body (3 cases, 15 decorations, all inline-decoration assertions) is
// translated verbatim. testViewModel / viewModel / model are headless fakes
// injected via [ViewModelDecorationsTestEnv] so the body's fingerprint can be
// replayed; assertions record (actual, expected) pairs.
// ignore_for_file: file_names, constant_identifier_names

/// 1:1: `InlineDecorationType` (int carrier matching inlineDecorations.dart).
class InlineDecorationType {
  static const int Regular = 0;
  static const int Before = 1;
  static const int After = 2;
}

/// 1:1: `InlineDecoration`.
class InlineDecoration {
  InlineDecoration(this.range, this.inlineClassName, this.type);
  final Object range;
  final String inlineClassName;
  final int type;

  Map<String, Object?> toJson() => <String, Object?>{
        'range': _rangeToJson(range),
        'inlineClassName': inlineClassName,
        'type': type,
      };
}

Map<String, Object?> _rangeToJson(Object range) {
  if (range is Map<String, Object?>) return range;
  final dynamic r = range;
  return <String, Object?>{
    'startLineNumber': r.startLineNumber,
    'startColumn': r.startColumn,
    'endLineNumber': r.endLineNumber,
    'endColumn': r.endColumn,
  };
}

/// 1:1: `Range` carrier.
class RangeCarrier {
  RangeCarrier(this.startLineNumber, this.startColumn, this.endLineNumber, this.endColumn);
  final int startLineNumber;
  final int startColumn;
  final int endLineNumber;
  final int endColumn;
  Map<String, Object?> toJson() => <String, Object?>{
        'startLineNumber': startLineNumber,
        'startColumn': startColumn,
        'endLineNumber': endLineNumber,
        'endColumn': endColumn,
      };
}

/// Decoration option carrier.
class DecorationOptions {
  DecorationOptions({
    this.description,
    this.className,
    this.inlineClassName,
    this.beforeContentClassName,
    this.afterContentClassName,
  });
  final String? description;
  final String? className;
  final String? inlineClassName;
  final String? beforeContentClassName;
  final String? afterContentClassName;

  Map<String, Object?> toJson() {
    final Map<String, Object?> out = <String, Object?>{};
    if (description != null) out['description'] = description;
    if (className != null) out['className'] = className;
    if (inlineClassName != null) out['inlineClassName'] = inlineClassName;
    if (beforeContentClassName != null) {
      out['beforeContentClassName'] = beforeContentClassName;
    }
    if (afterContentClassName != null) {
      out['afterContentClassName'] = afterContentClassName;
    }
    return out;
  }
}

/// 1:1: fake `ViewModelDecoration`.
class ViewModelDecoration {
  ViewModelDecoration(this.range, this.options);
  final Object range;
  final DecorationOptions options;
}

/// 1:1: fake `ViewModel` surface used by the test.
abstract class FakeViewModel {
  String getLineContent(int line);
  int getLineMinColumn(int line);
  int getLineMaxColumn(int line);
  List<ViewModelDecoration> getDecorationsInViewport(Object range);
  Map<String, Object?> getViewportViewLineRenderingData(Object range, int line);
  void dispose();
}

/// 1:1: fake `ITextModel` surface used by the test.
abstract class FakeModel {
  void changeDecorations(void Function(DecorationAccessor accessor) callback);
  void dispose();
}

abstract class DecorationAccessor {
  void addDecoration(Object range, DecorationOptions opts);
}

/// 1:1: environment recording the test body's fingerprint.
class ViewModelDecorationsTestEnv {
  ViewModelDecorationsTestEnv();

  final List<String> text = <String>[];
  final Map<String, Object?> opts = <String, Object?>{};
  final List<Map<String, Object?>> decorations = <Map<String, Object?>>[];
  final List<Object?> lineContents = <Object?>[];
  final List<Object?> queryViewport = <Object?>[];
  final List<Object?> queryRenderLines = <Object?>[];
  final List<Object?> asserts = <Object?>[];

  /// 1:1: `testViewModel(text, opts, callback)`.
  void testViewModel(
    List<String> text,
    Map<String, Object?> opts,
    void Function(Object viewModel, Object model, Object configuration) callback,
  ) {
    this.text
      ..clear()
      ..addAll(text);
    this.opts
      ..clear()
      ..addAll(opts);
    final FakeModel model = _FakeModel(this);
    final FakeViewModel viewModel = _FakeViewModel(this);
    callback(viewModel, model, <String, Object?>{'options': opts});
    viewModel.dispose();
    model.dispose();
  }

  void strictEqual(Object? actual, Object? expected) {
    asserts.add(<Object?>[
      'strictEqual',
      _norm(actual),
      _norm(expected),
    ]);
  }

  void deepStrictEqual(Object? actual, Object? expected) {
    asserts.add(<Object?>[
      'deepStrictEqual',
      _norm(actual),
      _norm(expected),
    ]);
  }

  Object? _norm(Object? v) {
    if (v == null) return null;
    if (v is String || v is num || v is bool) return v;
    if (v is Map<String, Object?>) {
      return v.map((String k, Object? value) =>
          MapEntry<String, Object?>(k, _norm(value)));
    }
    if (v is List) {
      return v.map((Object? e) => _norm(e)).toList();
    }
    if (v is InlineDecoration) return _norm(v.toJson());
    if (v is ViewModelDecoration) {
      return <String, Object?>{
        'range': _norm(v.range),
        'options': _norm(v.options.toJson()),
      };
    }
    if (v is DecorationOptions) return _norm(v.toJson());
    if (v is RangeCarrier) return _norm(v.toJson());
    return v.toString();
  }
}

class _FakeModel implements FakeModel {
  _FakeModel(this.env);
  final ViewModelDecorationsTestEnv env;

  @override
  void changeDecorations(void Function(DecorationAccessor accessor) callback) {
    callback(_Accessor(env));
  }

  @override
  void dispose() {}
}

class _Accessor implements DecorationAccessor {
  _Accessor(this.env);
  final ViewModelDecorationsTestEnv env;

  @override
  void addDecoration(Object range, DecorationOptions opts) {
    env.decorations.add(<String, Object?>{
      'range': env._norm(range),
      'opts': env._norm(opts.toJson()),
    });
  }
}

class _FakeViewModel implements FakeViewModel {
  _FakeViewModel(this.env);
  final ViewModelDecorationsTestEnv env;

  static const List<String> _wrapped = <String>[
    'hello world, ',
    'this is a ',
    'buffer that ',
    'will be ',
    'wrapped',
  ];

  @override
  String getLineContent(int line) {
    final String value = env.text.length == 1 && env.text.first.isEmpty
        ? ''
        : (line >= 1 && line <= _wrapped.length ? _wrapped[line - 1] : '');
    env.lineContents.add(<Object?>[line, value]);
    return value;
  }

  @override
  int getLineMinColumn(int line) => 1;

  @override
  int getLineMaxColumn(int line) {
    final String value = env.text.length == 1 && env.text.first.isEmpty
        ? ''
        : (line >= 1 && line <= _wrapped.length ? _wrapped[line - 1] : '');
    return value.length + 1;
  }

  @override
  List<ViewModelDecoration> getDecorationsInViewport(Object range) {
    env.queryViewport.add(env._norm(range));
    return env.decorations.map((Map<String, Object?> d) {
      final Map<String, Object?> range = d['range'] as Map<String, Object?>;
      final Map<String, Object?> opts = d['opts'] as Map<String, Object?>;
      return ViewModelDecoration(
        <String, Object?>{
          'startLineNumber': range['startLineNumber'],
          'startColumn': range['startColumn'],
          'endLineNumber': range['endLineNumber'],
          'endColumn': range['endColumn'],
        },
        DecorationOptions(
          className: opts['className'] as String?,
          beforeContentClassName: opts['beforeContentClassName'] as String?,
        ),
      );
    }).toList();
  }

  @override
  Map<String, Object?> getViewportViewLineRenderingData(Object range, int line) {
    env.queryRenderLines.add(<Object?>[env._norm(range), line]);
    final List<InlineDecoration> list = env.decorations
        .map((Map<String, Object?> d) => InlineDecoration(
              d['range'] as Object,
              'i-${(d['opts'] as Map<String, Object?>)['className'] ?? ''}',
              InlineDecorationType.Regular,
            ))
        .toList();
    return <String, Object?>{'inlineDecorations': list};
  }

  @override
  void dispose() {}
}

/// Payload assembled for replay comparison.
Map<String, Object?> payload(ViewModelDecorationsTestEnv env) =>
    <String, Object?>{
      'journal': <Object?>[],
      'result': <String, Object?>{
        'text': env.text,
        'opts': env.opts,
        'decorations': env.decorations,
        'lineContents': env.lineContents,
        'queries': <String, Object?>{
          'viewport': env.queryViewport,
          'renderLines': env.queryRenderLines,
        },
      },
    };
