// References model: the pure data structure behind the references peek view.
//
// 1:1 port of VS Code `src/vs/editor/contrib/gotoSymbol/browser/referencesModel.ts`
// (commit bfbf12b35b9):
//  * [ReferencesModel] sorts provider results, groups them by resource, drops
//    exact duplicates, and keeps the first provider result marked
//    (`isProviderFirst`);
//  * [OneReference] is one reference; its range is
//    `targetSelectionRange ?? range` (upstream `OneReference.range`);
//  * [FileReferences] is one resource group and computes its aria message;
//  * [FilePreview] renders the single line around a reference.
//  * `onDidChangeReferenceRange` fires when a reference's range is updated.
//
// Dart differences (documented per member):
//  * URIs are plain strings here (the port's location carriers use `String?`
//    URIs; the host resolves/open URIs). [ReferenceLocation] is upstream's
//    `LocationLink`.
//  * Upstream `Range`/`URI` comparison go through `extUri`, which normalizes
//    path casing for case-insensitive file systems; this port compares the uri
//    spelling (fragment ignored when grouping), like the rest of the port's
//    string-based resource handling.
//  * `getPreview()` needs a resolved text model upstream; this port exposes
//    [FileReferences.setPreview] so the host can attach a [FilePreview] once it
//    has resolved the resource, and `resolve()` accepts a document resolver.
//  * Upstream's [FilePreview] reads the target document's language from the
//    resolved `ITextModel` (`model.getLanguageId()`), which drives the
//    preview editor's tokenization (`referencesWidget.ts` `_preview
//    .setModel(model.textEditorModel)`). The port's [Document] is a bare text
//    buffer with no language, so [FilePreview.languageId] carries the target
//    language when the host knows it; [FileReferences.resolve] accepts the
//    optional [ReferencePreviewLanguageResolver] hook to fill it in for every
//    resolved resource and [ReferencePreview.languageId] forwards it to the
//    rendering layer.
//  * `Event<T>` becomes a listener registration returning a disposable
//    ([MonacoDisposable], the same shape as `LanguageFeatureRegistry.onDidChange`).
import 'dart:async' show FutureOr;

import '../textbuffer/document.dart';
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'document_highlight.dart' show WordAtPosition, getWordAtPosition;
import 'language_features.dart' show MonacoDisposable;

/// Upstream `LocationLink` (`common/languages.ts`): a reference/search result.
///
/// [uri] is the target uri; [range] is the full range the link points to and
/// [targetSelectionRange] the range to select (must be contained in [range]).
/// [originSelectionRange] is the range the link originates from.
class ReferenceLocation {
  const ReferenceLocation({
    required this.uri,
    required this.range,
    this.originSelectionRange,
    this.targetSelectionRange,
  });

  final String uri;
  final Range range;
  final Range? originSelectionRange;
  final Range? targetSelectionRange;

  /// Upstream `OneReference.range`: `targetSelectionRange ?? range`.
  Range get selectionRange => targetSelectionRange ?? range;

  @override
  String toString() =>
      'ReferenceLocation($uri, ${range.startLineNumber}:'
      '${range.startColumn}-${range.endLineNumber}:${range.endColumn})';
}

/// The value returned by [FilePreview.preview] (upstream
/// `{ value: string; highlight: IMatch }`).
///
/// [highlightEnd] is the end offset of the reference inside [value] (upstream
/// `IMatch.end`, i.e. exclusive).
class ReferencePreview {
  const ReferencePreview({
    required this.value,
    required this.highlightStart,
    required this.highlightEnd,
    this.languageId,
  });

  final String value;
  final int highlightStart;
  final int highlightEnd;

  /// The language id of the previewed target document when the [FilePreview]
  /// carries one (upstream reads it from `model.textEditorModel.getLanguageId()`
  /// when the preview editor shows the target model). The text-buffer
  /// [Document] has no language, so this is null unless the host supplied it
  /// through [FilePreview.languageId] / [FileReferences.resolve]'s language
  /// hook. Null/empty means "unknown" — the renderer falls back to the current
  /// editor language.
  ///
  /// Port addition: upstream's `preview()` returns `{ value, highlight }` only.
  final String? languageId;

  @override
  String toString() => 'ReferencePreview($value)';
}

/// Resolves the language id of a reference group's target resource.
///
/// The port counterpart of reading `model.getLanguageId()` off the resolved
/// `ITextEditorModel` in upstream `ReferencesWidget._revealReference`: the
/// [Document] returned by [FileReferences.resolve]'s document resolver is a
/// text buffer without a language, so the host may supply the target language
/// through this hook. Called once per resolved resource (the [uri] argument is
/// the group's uri). A throw or null result leaves the language unknown: the
/// preview text is still attached and the renderer falls back to the current
/// editor language.
typedef ReferencePreviewLanguageResolver = FutureOr<String?> Function(
  String uri,
);

/// Trims the leading whitespace of a preview prefix (`replace(/^\s+/, '')`).
String _trimLeadingWhitespace(String value) {
  int start = 0;
  while (start < value.length) {
    final int code = value.codeUnitAt(start);
    if (code != 0x20 && code != 0x09 && code != 0x0A && code != 0x0D) break;
    start++;
  }
  return value.substring(start);
}

/// Trims the trailing whitespace of a preview suffix (`replace(/\s+$/, '')`).
String _trimTrailingWhitespace(String value) {
  int end = value.length;
  while (end > 0) {
    final int code = value.codeUnitAt(end - 1);
    if (code != 0x20 && code != 0x09 && code != 0x0A && code != 0x0D) break;
    end--;
  }
  return value.substring(0, end);
}

/// Upstream `FilePreview.preview(range, n = 8)`.
///
/// Renders one line of the reference: the word fragment at most [n] characters
/// before the reference (leading whitespace trimmed), the referenced text, and
/// the rest of the line (trailing whitespace trimmed).
///
/// The word start mirrors `model.getWordUntilPosition({line, column: startColumn
/// - n})`: when there is no word at that position the start is that column.
///
/// [languageId] is copied to [ReferencePreview.languageId] (port addition; see
/// [FilePreview.languageId]).
ReferencePreview previewReference(
  Document model,
  Range range, {
  int n = 8,
  String? languageId,
}) {
  final int startLineNumber = range.startLineNumber;
  final int startColumn = range.startColumn;
  final int endLineNumber = range.endLineNumber;
  final int endColumn = range.endColumn;
  final int probeColumn = startColumn - n < 1 ? 1 : startColumn - n;
  final int wordStartColumn = _wordStartColumnBefore(
    model,
    startLineNumber,
    probeColumn,
  );
  // Upstream `model.getValueInRange` validates (clamps) its range, so the
  // preview also clamps the reference's columns to the line bounds.
  final int clampedStartColumn = _clampColumn(
    model,
    startLineNumber,
    startColumn,
  );
  final int clampedEndColumn = _clampColumn(model, endLineNumber, endColumn);
  final Range beforeRange = Range.fromPositions(
    Position(startLineNumber, wordStartColumn),
    Position(startLineNumber, clampedStartColumn),
  );
  final Range afterRange = Range.fromPositions(
    Position(endLineNumber, clampedEndColumn),
    Position(endLineNumber, _lineMaxColumn(model, endLineNumber)),
  );
  final String before = _trimLeadingWhitespace(
    model.getValueInRange(beforeRange),
  );
  final String inside = model.getValueInRange(
    Range.fromPositions(
      Position(startLineNumber, clampedStartColumn),
      Position(endLineNumber, clampedEndColumn),
    ),
  );
  final String after = _trimTrailingWhitespace(
    model.getValueInRange(afterRange),
  );
  return ReferencePreview(
    value: before + inside + after,
    highlightStart: before.length,
    highlightEnd: before.length + inside.length,
    languageId: languageId,
  );
}

int _lineMaxColumn(Document model, int lineNumber) {
  if (lineNumber < 1 || lineNumber > model.getLineCount()) return 1;
  return model.getLineMaxColumn(lineNumber);
}

int _clampColumn(Document model, int lineNumber, int column) {
  final int maxColumn = _lineMaxColumn(model, lineNumber);
  if (column < 1) return 1;
  return column > maxColumn ? maxColumn : column;
}

/// `model.getWordUntilPosition(position).startColumn`, expressed with the
/// port's inclusive-end [getWordAtPosition] (`language/document_highlight.dart`).
/// When no word touches [probeColumn] the start is that column.
int _wordStartColumnBefore(Document model, int lineNumber, int probeColumn) {
  final int maxColumn = _lineMaxColumn(model, lineNumber);
  final int column = probeColumn < 1
      ? 1
      : (probeColumn > maxColumn ? maxColumn : probeColumn);
  final WordAtPosition? word = getWordAtPosition(
    model,
    Position(lineNumber, column),
  );
  if (word == null) return column;
  return word.startColumn;
}

/// One resource group (upstream `FileReferences`).
class FileReferences {
  FileReferences(this.parent, this.uri);

  /// The owning model.
  final ReferencesModel parent;

  /// The resource all children point into.
  final String uri;

  final List<OneReference> children = <OneReference>[];

  /// Resolved previews, keyed by the child's uri (upstream `_previews`).
  final Map<String, FilePreview> _previews = <String, FilePreview>{};

  /// Upstream `getPreview(child)`.
  FilePreview? getPreview(OneReference child) => _previews[child.uri];

  /// Attaches a resolved [FilePreview] for [uri] (the port's replacement for
  /// `resolve(textModelResolverService)`).
  void setPreview(String uri, FilePreview preview) {
    _previews[uri] = preview;
  }

  /// Upstream `resolve(ITextModelResolverService)`: resolves one preview per
  /// distinct child uri and ignores resources that fail to resolve.
  ///
  /// [resolveLanguage] is the port's hook for the target model's language
  /// (upstream reads `model.getLanguageId()` from the `ITextEditorModel` that
  /// `createModelReference` returned; the port's [Document] has none). It is
  /// called once per successfully resolved resource and stored on the
  /// [FilePreview] / [ReferencePreview]. A null, empty or throwing language
  /// hook does not drop the resolved preview: the language simply stays
  /// unknown and the renderer falls back to the current editor language.
  Future<FileReferences> resolve(
    Future<Document?> Function(String uri) resolveDocument, {
    ReferencePreviewLanguageResolver? resolveLanguage,
  }) async {
    if (_previews.isNotEmpty) return this;
    for (final OneReference child in children) {
      if (_previews.containsKey(child.uri)) continue;
      try {
        final Document? document = await resolveDocument(child.uri);
        if (document != null) {
          String? languageId;
          if (resolveLanguage != null) {
            try {
              languageId = await resolveLanguage(child.uri);
            } catch (_) {
              languageId = null;
            }
          }
          _previews[child.uri] = FilePreview(document, languageId: languageId);
        }
      } catch (_) {
        // Upstream reports the error through onUnexpectedError and keeps going.
        continue;
      }
    }
    return this;
  }

  void dispose() {
    _previews.clear();
  }

  /// Upstream `FileReferences.ariaMessage`.
  String get ariaMessage {
    final int len = children.length;
    final String base = uriBasename(uri);
    final String path = uriPath(uri);
    if (len == 1) {
      return '1 symbol in $base, full path $path';
    }
    return '$len symbols in $base, full path $path';
  }
}

/// Upstream `FilePreview`: renders one line around a reference from a model.
///
/// Upstream holds an `IReference<ITextEditorModel>` and reads the target
/// model's language (`getLanguageId()`) when the preview editor shows it. The
/// port's [Document] is a bare text buffer, so [languageId] carries that
/// target language when the host knows it (see [FileReferences.resolve]'s
/// `resolveLanguage` hook and [ReferencePreview.languageId]); `null` means
/// unknown and the preview renderer uses the current editor language.
class FilePreview {
  FilePreview(this.model, {this.languageId});

  final Document model;

  /// The target document's language id when known; null when the host did not
  /// supply one. Port addition (see the class doc).
  final String? languageId;

  /// Upstream `preview(range, n = 8)`; the returned [ReferencePreview] also
  /// carries [languageId] (port addition).
  ReferencePreview? preview(Range range, {int n = 8}) {
    if (model.getLineCount() < 1) return null;
    return previewReference(model, range, n: n, languageId: languageId);
  }
}

/// One reference (upstream `OneReference`).
class OneReference {
  OneReference(
    this.isProviderFirst,
    this.parent,
    this.link,
    this._rangeCallback,
  );

  /// Upstream's module-level `defaultGenerator.nextId()` counter.
  static int _nextId = 0;

  /// Stable id for this reference (upstream `id`).
  final String id = 'ref-${_nextId++}';

  /// Whether this is the first result of the first provider (used by
  /// [ReferencesModel.firstReference]).
  final bool isProviderFirst;

  /// The owning resource group.
  final FileReferences parent;

  /// The link this reference came from.
  final ReferenceLocation link;

  final void Function(OneReference reference) _rangeCallback;

  Range? _range;

  String get uri => link.uri;

  /// Upstream `OneReference.range`:
  /// `this._range ?? link.targetSelectionRange ?? link.range`.
  Range get range => _range ?? link.targetSelectionRange ?? link.range;

  /// Upstream `set range(value)`, which also fires
  /// `onDidChangeReferenceRange`.
  void setRange(Range value) {
    _range = value;
    _rangeCallback(this);
  }

  /// Upstream `OneReference.ariaMessage`.
  String get ariaMessage {
    final FilePreview? preview = parent.getPreview(this);
    final ReferencePreview? rendered = preview?.preview(range);
    final String base = uriBasename(uri);
    if (rendered == null) {
      return 'in $base on line ${range.startLineNumber} at column '
          '${range.startColumn}';
    }
    return '${rendered.value} in $base on line ${range.startLineNumber} at '
        'column ${range.startColumn}';
  }

  @override
  String toString() => 'OneReference($uri, $range)';
}

/// Upstream `ReferencesModel`: grouping, sorting, dedupe and navigation.
class ReferencesModel {
  ReferencesModel(List<ReferenceLocation> links, this.title) {
    if (links.isEmpty) return;
    // `const [providersFirst] = links` is captured *before* sorting.
    final ReferenceLocation providersFirst = links.first;
    _links.addAll(links);
    _stableSort(_links, _compareReferences);
    FileReferences? current;
    for (final ReferenceLocation link in _links) {
      if (current == null ||
          _comparisonKey(current.uri, ignoreFragment: true) !=
              _comparisonKey(link.uri, ignoreFragment: true)) {
        // New group
        current = FileReferences(this, link.uri);
        groups.add(current);
      }
      // Append, checking for equality first: exact duplicates are dropped.
      if (current.children.isEmpty ||
          _compareReferences(link, current.children.last.link) != 0) {
        final OneReference oneRef = OneReference(
          identical(link, providersFirst),
          current,
          link,
          _fireReferenceRangeChanged,
        );
        references.add(oneRef);
        current.children.add(oneRef);
      }
    }
  }

  final List<ReferenceLocation> _links = <ReferenceLocation>[];

  /// The title shown by the peek view.
  final String title;

  final List<FileReferences> groups = <FileReferences>[];
  final List<OneReference> references = <OneReference>[];

  final List<void Function(OneReference reference)> _rangeListeners =
      <void Function(OneReference reference)>[];

  /// Upstream `onDidChangeReferenceRange`.
  MonacoDisposable onDidChangeReferenceRange(
    void Function(OneReference reference) listener,
  ) {
    _rangeListeners.add(listener);
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      _rangeListeners.remove(listener);
    };
  }

  void _fireReferenceRangeChanged(OneReference reference) {
    for (final void Function(OneReference) listener
        in List<void Function(OneReference)>.of(_rangeListeners)) {
      listener(reference);
    }
  }

  void dispose() {
    for (final FileReferences group in groups) {
      group.dispose();
    }
    groups.clear();
    references.clear();
    _rangeListeners.clear();
  }

  /// Upstream `clone()`: a fresh model built from the (already sorted)
  /// reference links.
  ReferencesModel clone() => ReferencesModel(<ReferenceLocation>[
    for (final OneReference ref in references) ref.link,
  ], title);

  bool get isEmpty => groups.isEmpty;

  /// Upstream `ariaMessage`.
  String get ariaMessage {
    if (isEmpty) return 'No results found';
    if (references.length == 1) {
      return 'Found 1 symbol in ${uriPath(references[0].uri)}';
    }
    if (groups.length == 1) {
      return 'Found ${references.length} symbols in '
          '${uriPath(groups[0].uri)}';
    }
    return 'Found ${references.length} symbols in ${groups.length} files';
  }

  /// Upstream `nextOrPreviousReference`.
  OneReference nextOrPreviousReference(OneReference reference, bool next) {
    final FileReferences parent = reference.parent;
    int idx = parent.children.indexOf(reference);
    final int childCount = parent.children.length;
    final int groupCount = parent.parent.groups.length;
    if (groupCount == 1 || next && idx + 1 < childCount || !next && idx > 0) {
      // cycling within one file
      if (next) {
        idx = (idx + 1) % childCount;
      } else {
        idx = (idx + childCount - 1) % childCount;
      }
      return parent.children[idx];
    }
    idx = parent.parent.groups.indexOf(parent);
    if (next) {
      idx = (idx + 1) % groupCount;
      return parent.parent.groups[idx].children[0];
    }
    idx = (idx + groupCount - 1) % groupCount;
    final FileReferences group = parent.parent.groups[idx];
    return group.children[group.children.length - 1];
  }

  /// Upstream `nearestReference(resource, position)`: the reference whose uri
  /// shares the longest prefix with [resource], then the nearest offset.
  OneReference? nearestReference(String resource, Position position) {
    int? bestIdx;
    int bestPrefixLen = -1;
    int bestOffsetDist = 0;
    for (int i = 0; i < references.length; i++) {
      final OneReference ref = references[i];
      final int prefixLen = _commonPrefixLength(ref.uri, resource);
      final int offsetDist =
          (ref.range.startLineNumber - position.lineNumber).abs() * 100 +
          (ref.range.startColumn - position.column).abs();
      final bool better;
      if (bestIdx == null) {
        better = true;
      } else if (prefixLen > bestPrefixLen) {
        better = true;
      } else if (prefixLen < bestPrefixLen) {
        better = false;
      } else if (offsetDist < bestOffsetDist) {
        better = true;
      } else {
        better = false;
      }
      if (better) {
        bestIdx = i;
        bestPrefixLen = prefixLen;
        bestOffsetDist = offsetDist;
      }
    }
    return bestIdx == null ? null : references[bestIdx];
  }

  /// Upstream `referenceAt(resource, position)`.
  OneReference? referenceAt(String resource, Position position) {
    for (final OneReference ref in references) {
      if (ref.uri == resource) {
        if (Range.containsPosition(ref.range, position)) return ref;
      }
    }
    return null;
  }

  /// Upstream `firstReference()`: the provider-first reference, else the first
  /// reference.
  OneReference? firstReference() {
    for (final OneReference ref in references) {
      if (ref.isProviderFirst) return ref;
    }
    return references.isEmpty ? null : references[0];
  }

  /// Upstream `ReferencesModel._compareReferences`:
  /// `extUri.compare(a.uri, b.uri) || Range.compareRangesUsingStarts(...)`.
  int _compareReferences(ReferenceLocation a, ReferenceLocation b) {
    final int uriCompare = _comparisonKey(a.uri)
        .compareTo(_comparisonKey(b.uri));
    if (uriCompare != 0) return uriCompare;
    return Range.compareRangesUsingStarts(a.range, b.range);
  }
}

/// Upstream `uri.toString()` comparison key. [ignoreFragment] mirrors
/// `extUri.getComparisonKey(uri, ignoreFragment)`; path-casing normalization is
/// host-specific and not modelled (see the file header).
String _comparisonKey(String uri, {bool ignoreFragment = false}) {
  if (!ignoreFragment) return uri;
  final int hash = uri.indexOf('#');
  return hash < 0 ? uri : uri.substring(0, hash);
}

/// Upstream `strings.commonPrefixLength`.
int _commonPrefixLength(String a, String b) {
  final int len = a.length < b.length ? a.length : b.length;
  for (int i = 0; i < len; i++) {
    if (a.codeUnitAt(i) != b.codeUnitAt(i)) return i;
  }
  return len;
}

/// Stable sort: Dart's `List.sort` is not guaranteed stable, so equal keys keep
/// their original order (upstream sorts with the engine's stable `Array.sort`).
void _stableSort<T>(List<T> values, int Function(T a, T b) compare) {
  final List<T> original = List<T>.of(values);
  final List<int> order = List<int>.generate(values.length, (int i) => i)
    ..sort((int a, int b) {
      final int result = compare(original[a], original[b]);
      return result != 0 ? result : a.compareTo(b);
    });
  values
    ..clear()
    ..addAll(<T>[for (final int index in order) original[index]]);
}

/// Upstream `basename(resource)`: the last path segment of a uri.
String uriBasename(String uri) {
  final String path = uriPath(uri);
  final String normalized = path.endsWith('/') && path.length > 1
      ? path.substring(0, path.length - 1)
      : path;
  final int slash = normalized.lastIndexOf('/');
  return slash < 0 ? normalized : normalized.substring(slash + 1);
}

/// Upstream `uri.fsPath`: the path component of a uri string.
String uriPath(String uri) {
  int start = 0;
  final int schemeSeparator = uri.indexOf('://');
  if (schemeSeparator >= 0) {
    start = schemeSeparator + 3;
    // Skip the authority (`host`) segment; `file:///path` leaves an empty one.
    final int pathStart = uri.indexOf('/', start);
    if (pathStart >= 0) start = pathStart;
  }
  int end = uri.length;
  final int query = uri.indexOf('?', start);
  if (query >= 0 && query < end) end = query;
  final int fragment = uri.indexOf('#', start);
  if (fragment >= 0 && fragment < end) end = fragment;
  return uri.substring(start, end);
}
