// ---------------------------------------------------------------------------
// Port of vscode/src/vs/editor/contrib/drop_or_paste_into/browser/defaultProviders.ts
// (266 lines). Translated 1:1. Do not refactor.
//
// Adaptations: erased TS interfaces (`DocumentPasteEdit`, sessions,
// `IWorkspaceContextService`) are read via `as dynamic`; module-level feature
// registrations are exposed as functions.
// ---------------------------------------------------------------------------

import '../../../../base/common/arrays.dart' show coalesce;
import '../../../../base/common/cancellation.dart' show CancellationToken;
import '../../../../base/common/data_transfer.dart' show UriList;
import '../../../../base/common/hierarchical_kind.dart' show HierarchicalKind;
import '../../../../base/common/lifecycle.dart' show Disposable;
import '../../../../base/common/mime.dart' show Mimes;
import '../../../../base/common/network.dart' show Schemas;
import '../../../../base/common/resources.dart' show relativePath;
import '../../../../base/common/uri.dart' show URI;
import '../../../../nls.dart' show localize;
import '../../../common/language_selector.dart' show LanguageFilter;
import '../../../common/languages.dart' show DocumentPasteTriggerKind;

Object? _field(Object edit, String key) =>
    edit is Map ? edit[key] : (edit as dynamic).noSuchMethod(Invocation.getter(Symbol(key)));

/// 1:1: `abstract class SimplePasteAndDropProvider`.
abstract class SimplePasteAndDropProvider {
  SimplePasteAndDropProvider(this.kind)
      : providedDropEditKinds = <HierarchicalKind>[kind],
        providedPasteEditKinds = <HierarchicalKind>[kind];

  final HierarchicalKind kind;
  final List<HierarchicalKind> providedDropEditKinds;
  final List<HierarchicalKind> providedPasteEditKinds;
  final List<Object> copyMimeTypes = <Object>[];

  List<String>? get dropMimeTypes;
  List<String> get pasteMimeTypes;

  Future<Object?> _getEdit(Object dataTransfer, CancellationToken token);

  Future<Object?> provideDocumentPasteEdits(
    Object model,
    List<Object> ranges,
    Object dataTransfer,
    Object context,
    CancellationToken token,
  ) async {
    final Object? edit = await _getEdit(dataTransfer, token);
    if (edit == null) return null;
    return <String, Object?>{
      'edits': <Object?>[
        <String, Object?>{
          'insertText': _field(edit, 'insertText'),
          'title': _field(edit, 'title'),
          'kind': _field(edit, 'kind'),
          'handledMimeType': _field(edit, 'handledMimeType'),
          'yieldTo': _field(edit, 'yieldTo'),
        },
      ],
      'dispose': () {},
    };
  }

  Future<Object?> provideDocumentDropEdits(
    Object model,
    Object position,
    Object dataTransfer,
    CancellationToken token,
  ) async {
    final Object? edit = await _getEdit(dataTransfer, token);
    if (edit == null) return null;
    return <String, Object?>{
      'edits': <Object?>[
        <String, Object?>{
          'insertText': _field(edit, 'insertText'),
          'title': _field(edit, 'title'),
          'kind': _field(edit, 'kind'),
          'handledMimeType': _field(edit, 'handledMimeType'),
          'yieldTo': _field(edit, 'yieldTo'),
        },
      ],
      'dispose': () {},
    };
  }
}

/// 1:1: `export class DefaultTextPasteOrDropEditProvider`.
class DefaultTextPasteOrDropEditProvider extends SimplePasteAndDropProvider {
  DefaultTextPasteOrDropEditProvider()
      : super(HierarchicalKind.Empty.append(<String>['text', 'plain']));

  static const String id = 'text';

  @override
  List<String> get dropMimeTypes => <String>[Mimes.text];
  @override
  List<String> get pasteMimeTypes => <String>[Mimes.text];

  final String _id = id;
  String get providerId => _id;

  @override
  Future<Object?> _getEdit(Object dataTransfer, CancellationToken token) async {
    final Object? textEntry = (dataTransfer as dynamic).get(Mimes.text);
    if (textEntry == null) return null;
    if ((dataTransfer as dynamic).has(Mimes.uriList)) return null;
    final String insertText = await (textEntry as dynamic).asString() as String;
    return <String, Object?>{
      'handledMimeType': Mimes.text,
      'title': localize('text.label', 'Insert Plain Text'),
      'insertText': insertText,
      'kind': kind,
    };
  }
}

Future<List<Map<String, Object?>>> _extractUriList(Object dataTransfer) async {
  final Object? urlListEntry = (dataTransfer as dynamic).get(Mimes.uriList);
  if (urlListEntry == null) return <Map<String, Object?>>[];
  final String strUriList = await (urlListEntry as dynamic).asString() as String;
  final List<Map<String, Object?>> entries = <Map<String, Object?>>[];
  for (final String entry in UriList.parse(strUriList)) {
    try {
      entries.add(<String, Object?>{
        'uri': URI.parse(entry),
        'originalText': entry,
      });
    } catch (_) {}
  }
  return entries;
}

class PathProvider extends SimplePasteAndDropProvider {
  PathProvider() : super(HierarchicalKind.Empty.append(<String>['uri', 'path', 'absolute']));

  @override
  List<String> get dropMimeTypes => <String>[Mimes.uriList];
  @override
  List<String> get pasteMimeTypes => <String>[Mimes.uriList];

  @override
  Future<Object?> _getEdit(Object dataTransfer, CancellationToken token) async {
    final List<Map<String, Object?>> entries = await _extractUriList(dataTransfer);
    if (entries.isEmpty || token.isCancellationRequested) return null;

    int uriCount = 0;
    final String insertText = entries
        .map((Map<String, Object?> e) {
          final URI uri = e['uri'] as URI;
          if (uri.scheme == Schemas.file) {
            return uri.fsPath;
          }
          uriCount++;
          return e['originalText'] as String;
        })
        .join(' ');

    final String label;
    if (uriCount > 0) {
      label = entries.length > 1
          ? localize('defaultDropProvider.uriList.uris', 'Insert Uris')
          : localize('defaultDropProvider.uriList.uri', 'Insert Uri');
    } else {
      label = entries.length > 1
          ? localize('defaultDropProvider.uriList.paths', 'Insert Paths')
          : localize('defaultDropProvider.uriList.path', 'Insert Path');
    }

    return <String, Object?>{
      'handledMimeType': Mimes.uriList,
      'insertText': insertText,
      'title': label,
      'kind': kind,
    };
  }
}

class RelativePathProvider extends SimplePasteAndDropProvider {
  RelativePathProvider(this._workspaceContextService)
      : super(HierarchicalKind.Empty.append(<String>['uri', 'path', 'relative']));

  final Object _workspaceContextService;

  @override
  List<String> get dropMimeTypes => <String>[Mimes.uriList];
  @override
  List<String> get pasteMimeTypes => <String>[Mimes.uriList];

  @override
  Future<Object?> _getEdit(Object dataTransfer, CancellationToken token) async {
    final List<Map<String, Object?>> entries = await _extractUriList(dataTransfer);
    if (entries.isEmpty || token.isCancellationRequested) return null;

    final List<String> relativeUris = coalesce(entries
        .map((Map<String, Object?> e) {
          final Object? root = (_workspaceContextService as dynamic)
              .getWorkspaceFolder(e['uri']);
          return root == null
              ? null
              : relativePath((root as dynamic).uri as URI, e['uri'] as URI);
        })
        .toList());
    if (relativeUris.isEmpty) return null;

    return <String, Object?>{
      'handledMimeType': Mimes.uriList,
      'insertText': relativeUris.join(' '),
      'title': entries.length > 1
          ? localize('defaultDropProvider.uriList.relativePaths',
              'Insert Relative Paths')
          : localize('defaultDropProvider.uriList.relativePath',
              'Insert Relative Path'),
      'kind': kind,
    };
  }
}

class PasteHtmlProvider {
  PasteHtmlProvider()
      : kind = HierarchicalKind('html'),
        providedPasteEditKinds = <HierarchicalKind>[HierarchicalKind('html')];

  final HierarchicalKind kind;
  final List<HierarchicalKind> providedPasteEditKinds;
  final List<Object> copyMimeTypes = <Object>[];
  final List<String> pasteMimeTypes = <String>['text/html'];
  final List<Map<String, Object?>> _yieldTo = <Map<String, Object?>>[
    <String, Object?>{'mimeType': Mimes.text},
  ];

  Future<Object?> provideDocumentPasteEdits(
    Object model,
    List<Object> ranges,
    Object dataTransfer,
    Object context,
    CancellationToken token,
  ) async {
    final Object? only = (context as dynamic).only;
    if ((context as dynamic).triggerKind != DocumentPasteTriggerKind.PasteAs &&
        (only == null || !(only as HierarchicalKind).contains(kind))) {
      return null;
    }
    final Object? entry = (dataTransfer as dynamic).get('text/html');
    final String? htmlText =
        entry == null ? null : await (entry as dynamic).asString() as String;
    if (htmlText == null || htmlText.isEmpty || token.isCancellationRequested) {
      return null;
    }
    return <String, Object?>{
      'dispose': () {},
      'edits': <Object?>[
        <String, Object?>{
          'insertText': htmlText,
          'yieldTo': _yieldTo,
          'title': localize('pasteHtmlLabel', 'Insert HTML'),
          'kind': kind,
        },
      ],
    };
  }
}

final LanguageFilter _genericLanguageSelector = LanguageFilter(
  scheme: '*',
  hasAccessToAllModels: true,
);

/// 1:1: `export class DefaultDropProvidersFeature`.
class DefaultDropProvidersFeature extends Disposable {
  DefaultDropProvidersFeature(
    Object languageFeaturesService,
    Object workspaceContextService,
  ) : super() {
    register((languageFeaturesService as dynamic).documentDropEditProvider
        .register(_genericLanguageSelector,
            DefaultTextPasteOrDropEditProvider()));
    register((languageFeaturesService as dynamic).documentDropEditProvider
        .register(_genericLanguageSelector, PathProvider()));
    register((languageFeaturesService as dynamic).documentDropEditProvider
        .register(_genericLanguageSelector,
            RelativePathProvider(workspaceContextService)));
  }
}

/// 1:1: `export class DefaultPasteProvidersFeature`.
class DefaultPasteProvidersFeature extends Disposable {
  DefaultPasteProvidersFeature(
    Object languageFeaturesService,
    Object workspaceContextService,
  ) : super() {
    register((languageFeaturesService as dynamic).documentPasteEditProvider
        .register(_genericLanguageSelector,
            DefaultTextPasteOrDropEditProvider()));
    register((languageFeaturesService as dynamic).documentPasteEditProvider
        .register(_genericLanguageSelector, PathProvider()));
    register((languageFeaturesService as dynamic).documentPasteEditProvider
        .register(_genericLanguageSelector,
            RelativePathProvider(workspaceContextService)));
    register((languageFeaturesService as dynamic).documentPasteEditProvider
        .register(_genericLanguageSelector, PasteHtmlProvider()));
  }
}
