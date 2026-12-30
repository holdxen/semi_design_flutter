// Inlay-hint providers, their model, and the feature service.
//
// Upstream reference (`bfbf12b35b9`):
//  * `src/vs/editor/common/languages.ts` — `InlayHintKind`, `InlayHintLabelPart`,
//    `InlayHint`, `InlayHintList`, `InlayHintsProvider` (`provideInlayHints`,
//    optional `resolveInlayHint`, optional `onDidChangeInlayHints`);
//  * `src/vs/editor/contrib/inlayHints/browser/inlayHints.ts` —
//    `InlayHintAnchor`, `InlayHintItem` (`with` / `resolve`), the
//    `InlayHintsFragments.create` grouping/anchoring/sorting rules and
//    `asCommandLink`.
//
// Dart shape differences (each mirrored next to the member it affects):
//  * upstream `Event<void>` becomes a `Stream<void>` ([InlayHintChangeProvider]),
//    the shape the LSP binding already exposes for `workspace/inlayHint/refresh`;
//  * upstream's optional provider members (`resolveInlayHint?`,
//    `onDidChangeInlayHints?`) become separate capability interfaces, following
//    the `CodeLensResolveProvider` pattern this port already uses (a Dart
//    interface cannot express an optional member);
//  * `label: string | InlayHintLabelPart[]` stays [MonacoInlayHint.label] (the
//    joined text the existing render path consumes) plus
//    [MonacoInlayHint.labelParts] for the per-part `tooltip` / `command` /
//    `location`; [MonacoInlayHint.parts] normalises a string label to a single
//    part exactly like upstream's
//    `typeof label === 'string' ? [{ label }] : label`;
//  * `HintsFragments.create` takes the ordered providers instead of a registry
//    (the port's registry is keyed by language id, which `Document` does not
//    carry) and accepts an optional line-token callback for the token-range
//    anchor fallback, because `Document` has no tokenization part.
import 'dart:async' show StreamSubscription;

import '../controller/monaco_editor_controller.dart';
import '../textbuffer/document.dart';
import '../textbuffer/model_types.dart' show ValidAnnotatedEditOperation;
import '../textbuffer/position.dart';
import '../textbuffer/range.dart';
import 'code_lens.dart' show MonacoCommand;
import 'document_highlight.dart' show WordAtPosition, getWordAtPosition;
import 'formatting.dart' show MonacoTextEdit;
import 'language_features.dart';
import 'navigation.dart' show MonacoLocation;

/// 1:1: `export enum InlayHintKind` — `Type = 1`, `Parameter = 2`.
///
/// The port adds [other] for a hint whose provider supplied no kind
/// (`InlayHint.kind?: InlayHintKind`); upstream renders that case with the
/// plain `editorInlayHintBackground` / `editorInlayHintForeground` colours,
/// which is what [other] selects in the view layer.
enum InlayHintKind { type, parameter, other }

/// 1:1: `export interface InlayHintLabelPart`.
class InlayHintLabelPart {
  const InlayHintLabelPart({
    required this.label,
    this.tooltip,
    this.command,
    this.location,
  });

  final String label;

  /// `tooltip?: string | IMarkdownString` reduced to its text, like the rest of
  /// the port (`hover.dart`).
  final String? tooltip;

  /// `command?: Command` — executed when the part is clicked with the trigger
  /// modifier.
  final MonacoCommand? command;

  /// `location?: Location` — opened as a definition when the part is clicked
  /// with the trigger modifier (`inlayHintsLocations.ts`
  /// `goToDefinitionWithLocation`).
  final MonacoLocation? location;

  /// Whether the part is a link (`part.command || part.location` upstream).
  bool get isLink => command != null || location != null;

  @override
  String toString() => 'InlayHintLabelPart($label)';
}

/// 1:1: `export interface InlayHint`.
class MonacoInlayHint {
  const MonacoInlayHint({
    required this.position,
    required this.label,
    this.labelParts,
    this.kind = InlayHintKind.other,
    this.paddingLeft = true,
    this.paddingRight = true,
    this.tooltip,
    this.textEdits = const <MonacoTextEdit>[],
  });

  /// `position: IPosition` — where the hint is injected (before the word).
  final Position position;

  /// The joined label text. Upstream's `label` is either this exact string (the
  /// `label: string` case) or the concatenation of [labelParts].
  final String label;

  /// `label: InlayHintLabelPart[]` — the parts that carry `tooltip` / `command`
  /// / `location`. Null for a plain string label.
  final List<InlayHintLabelPart>? labelParts;

  /// `kind?: InlayHintKind`.
  final InlayHintKind kind;

  /// `paddingLeft?: boolean`. The port keeps `true` as the default (the existing
  /// render path and its tests rely on it); upstream leaves it undefined, which
  /// the controller treats as "no padding".
  final bool paddingLeft;

  /// `paddingRight?: boolean` — see [paddingLeft].
  final bool paddingRight;

  /// `tooltip?: string | IMarkdownString` reduced to its text.
  final String? tooltip;

  /// `textEdits?: TextEdit[]` — applied by the double-click gesture
  /// (`_installDblClickGesture`: `EditOperation.replace` per edit, executed as
  /// one `executeEdits('inlayHint.default')` batch).
  final List<MonacoTextEdit> textEdits;

  /// Upstream `RenderedInlayHintLabelPart.part` /
  /// `_updateHintsDecorators` normalisation: a string label is one part.
  List<InlayHintLabelPart> get parts =>
      labelParts ?? <InlayHintLabelPart>[InlayHintLabelPart(label: label)];

  /// Whether the hint can be accepted (double-click inserts [textEdits]).
  bool get hasTextEdits => textEdits.isNotEmpty;

  /// 1:1: `InlayHintItem._doResolve`:
  /// `hint.tooltip = newHint?.tooltip ?? hint.tooltip` (same for `label` and
  /// `textEdits`). `kind` / `padding*` / `position` stay untouched because
  /// upstream mutates only those three fields on the original hint object.
  MonacoInlayHint resolvedWith(MonacoInlayHint? newHint) {
    if (newHint == null) return this;
    return MonacoInlayHint(
      position: position,
      label: newHint.label,
      labelParts: newHint.labelParts,
      kind: kind,
      paddingLeft: paddingLeft,
      paddingRight: paddingRight,
      tooltip: newHint.tooltip ?? tooltip,
      textEdits: newHint.hasTextEdits ? newHint.textEdits : textEdits,
    );
  }

  @override
  String toString() => 'MonacoInlayHint($position, "$label")';
}

/// 1:1: `export interface InlayHintList` — `{ hints, dispose() }`.
///
/// `InlayHintsFragments` owns every returned list and disposes them when the
/// fragments are replaced (`this._disposables.add(list)` upstream).
class InlayHintList {
  InlayHintList({this.hints = const <MonacoInlayHint>[], this.onDispose});

  final List<MonacoInlayHint> hints;

  /// Upstream `dispose(): void`. Providers use it to release whatever the
  /// returned hints referenced.
  final void Function()? onDispose;

  bool _disposed = false;

  bool get isDisposed => _disposed;

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    onDispose?.call();
  }

  @override
  String toString() => 'InlayHintList(${hints.length} hints)';
}

/// The port's original provide contract: a plain list of hints.
///
/// Kept so the LSP binding and the existing `InlayHintService.provideHints`
/// callers keep their shapes; a provider that needs the upstream
/// `InlayHintList` (with `dispose`) implements [InlayHintListProvider] as well.
abstract interface class InlayHintProvider {
  Future<List<MonacoInlayHint>?> provideInlayHints(
    Document model,
    Range range,
    CancellationToken token,
  );
}

/// 1:1: `InlayHintsProvider.provideInlayHints` returning `InlayHintList`.
abstract interface class InlayHintListProvider {
  Future<InlayHintList?> provideInlayHintList(
    Document model,
    Range range,
    CancellationToken token,
  );
}

/// 1:1: `InlayHintsProvider.resolveInlayHint?` — resolves `tooltip`, `label`
/// and `textEdits` lazily (see [InlayHintItem.resolve]).
abstract interface class InlayHintResolveProvider {
  Future<MonacoInlayHint?> resolveInlayHint(
    MonacoInlayHint hint,
    CancellationToken token,
  );
}

/// 1:1: `InlayHintsProvider.onDidChangeInlayHints?`.
///
/// Upstream `Event<void>`; the port exposes the stream shape the LSP binding
/// already produces for `workspace/inlayHint/refresh`.
abstract interface class InlayHintChangeProvider {
  Stream<void> get onDidChangeInlayHints;
}

/// 1:1: `class InlayHintAnchor` — the range a hint is attached to and whether
/// the injected text goes before or after it.
enum InlayHintAnchorDirection { before, after }

class InlayHintAnchor {
  const InlayHintAnchor(this.range, this.direction);

  final Range range;
  final InlayHintAnchorDirection direction;

  @override
  String toString() => 'InlayHintAnchor($range, $direction)';
}

/// 1:1: `class RenderedInlayHintLabelPart` — the payload carried on injected
/// text (`attachedData`) so hover and the link gesture can find the part again.
class RenderedInlayHintLabelPart {
  const RenderedInlayHintLabelPart(this.item, this.index);

  final InlayHintItem item;
  final int index;

  /// Upstream `part`: `{ label }` for a string label, `label[index]` otherwise.
  InlayHintLabelPart get part => item.hint.parts[index];

  @override
  String toString() => 'RenderedInlayHintLabelPart($index, "${part.label}")';
}

/// 1:1: `class InlayHintItem`.
class InlayHintItem {
  InlayHintItem(this.hint, this.anchor, this.provider);

  /// The hint itself. Upstream mutates this object on resolve; the port
  /// replaces it with a [MonacoInlayHint.resolvedWith] copy.
  MonacoInlayHint hint;

  final InlayHintAnchor anchor;

  /// The provider that produced the hint — resolve only runs against it
  /// (upstream `InlayHintItem` stores the provider for the same reason).
  final InlayHintProvider provider;

  bool _isResolved = false;
  Future<void>? _currentResolve;

  bool get isResolved => _isResolved;

  /// 1:1: `InlayHintItem.with({ anchor })` — copies the resolved state.
  InlayHintItem withAnchor(InlayHintAnchor newAnchor) {
    final InlayHintItem result = InlayHintItem(hint, newAnchor, provider);
    result._isResolved = _isResolved;
    result._currentResolve = _currentResolve;
    return result;
  }

  /// 1:1: `InlayHintItem.resolve(token)`.
  ///
  /// * a provider without `resolveInlayHint` resolves nothing;
  /// * an active resolve is awaited first and the call retried afterwards (and
  ///   aborted when the token was cancelled meanwhile);
  /// * an already resolved item is not resolved again;
  /// * a throwing resolve leaves the item unresolved, keeping the original
  ///   `tooltip` / `label` / `textEdits`.
  Future<void> resolve(CancellationToken token) async {
    // Declared as `Object` so the `is!` test promotes to the capability
    // interface: Dart does not promote an unrelated `is` test on a variable
    // whose declared type is already an interface.
    final Object owner = provider;
    if (owner is! InlayHintResolveProvider) return;
    final Future<void>? active = _currentResolve;
    if (active != null) {
      await active;
      if (token.isCancelled) return;
      await resolve(token);
      return;
    }
    if (!_isResolved) {
      _currentResolve = _doResolve(owner, token).whenComplete(() {
        _currentResolve = null;
      });
    }
    await _currentResolve;
  }

  Future<void> _doResolve(
    InlayHintResolveProvider owner,
    CancellationToken token,
  ) async {
    try {
      final MonacoInlayHint? newHint = await owner.resolveInlayHint(hint, token);
      hint = hint.resolvedWith(newHint);
      _isResolved = true;
    } catch (_) {
      // 1:1 `onUnexpectedExternalError(err); this._isResolved = false;`
      _isResolved = false;
    }
  }

  @override
  String toString() => 'InlayHintItem($hint, $anchor)';
}

/// 1:1: `class InlayHintsFragments`.
///
/// Differences from upstream (documented once, at the class): the create
/// signature takes the ordered providers instead of a registry, and the anchor
/// token fallback is an optional callback because `Document` has no
/// tokenization part.
class InlayHintsFragments {
  InlayHintsFragments._(this.ranges, this.items, this.provider, this._lists);

  /// 1:1: `InlayHintsFragments.create`.
  ///
  /// * every provider is asked for every range (upstream
  ///   `ranges.map(async range => ...)` + `Promise.all`), and a throwing
  ///   provider only loses its own hints;
  /// * a provider's list is kept when it has hints **or** advertises
  ///   `onDidChangeInlayHints` (upstream keeps it so the change subscription
  ///   survives an empty provide pass);
  /// * hints are anchored to the word (or token) at their position, exactly as
  ///   upstream `_getRangeAtPosition` + the `wordRange.getStartPosition()
  ///   .isBefore(position)` direction rule;
  /// * items are sorted by position with the stable order upstream's
  ///   `items.sort((a, b) => Position.compare(a.hint.position, ...))` gives,
  ///   i.e. providers ordered by upstream `registry.ordered(model).reverse()`
  ///   (lowest priority first) — *not* [InlayHintService.provideHints], whose
  ///   legacy merge order is highest priority first.
  ///
  /// A cancelled token throws (`CancellationToken.throwIfCancelled`, the port's
  /// counterpart of upstream `throw new CancellationError()` after the awaits).
  static Future<InlayHintsFragments> create({
    required List<InlayHintProvider> providers,
    required Document model,
    required List<Range> ranges,
    CancellationToken? token,
    List<TokenSpan> Function(int lineNumber)? lineTokens,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    effectiveToken.throwIfCancelled();

    final List<_ProviderList> data = <_ProviderList>[];
    // 1:1: `registry.ordered(model).reverse()`.
    for (final InlayHintProvider provider in providers.reversed) {
      for (final Range range in ranges) {
        if (effectiveToken.isCancelled) break;
        InlayHintList? list;
        try {
          final Object candidate = provider;
          if (candidate is InlayHintListProvider) {
            list = await candidate.provideInlayHintList(
                model, range, effectiveToken);
          } else {
            final List<MonacoInlayHint>? hints =
                await provider.provideInlayHints(model, range, effectiveToken);
            if (hints != null) list = InlayHintList(hints: hints);
          }
        } catch (_) {
          // 1:1 `onUnexpectedExternalError(err)`.
          list = null;
        }
        if (list == null) continue;
        if (list.hints.isNotEmpty || provider is InlayHintChangeProvider) {
          data.add(_ProviderList(list, provider));
        } else {
          list.dispose();
        }
      }
    }
    effectiveToken.throwIfCancelled();

    final List<InlayHintItem> items = <InlayHintItem>[];
    final Set<InlayHintProvider> hintedProviders = <InlayHintProvider>{};
    final List<InlayHintList> lists = <InlayHintList>[];
    for (final _ProviderList entry in data) {
      lists.add(entry.list);
      hintedProviders.add(entry.provider);
      for (final MonacoInlayHint hint in entry.list.hints) {
        final Position position = _validatePosition(model, hint.position);
        final Range wordRange = _getRangeAtPosition(model, position,
            lineTokens: lineTokens);
        InlayHintAnchorDirection direction = InlayHintAnchorDirection.before;
        Range range;
        if (wordRange.getStartPosition().isBeforePosition(position)) {
          range = Range.fromPositions(wordRange.getStartPosition(), position);
          direction = InlayHintAnchorDirection.after;
        } else {
          range = Range.fromPositions(position, wordRange.getEndPosition());
        }
        items.add(InlayHintItem(hint, InlayHintAnchor(range, direction),
            entry.provider));
      }
    }
    // Stable: `List.sort` is not, upstream's `Array.sort` is. Position is the
    // only key upstream compares, so ties keep the provider order above.
    final List<int> indices = List<int>.generate(items.length, (int i) => i);
    indices.sort((int a, int b) {
      final int byPosition =
          Position.compare(items[a].hint.position, items[b].hint.position);
      return byPosition != 0 ? byPosition : a - b;
    });

    return InlayHintsFragments._(
      ranges,
      <InlayHintItem>[for (final int index in indices) items[index]],
      hintedProviders,
      lists,
    );
  }

  final List<Range> ranges;
  final List<InlayHintItem> items;

  /// Upstream `provider: Set<InlayHintsProvider>` — the providers whose
  /// `onDidChangeInlayHints` the caller should watch.
  final Set<InlayHintProvider> provider;

  final List<InlayHintList> _lists;
  bool _disposed = false;

  bool get isDisposed => _disposed;

  /// 1:1: `InlayHintsFragments.dispose()` — disposes every provider list.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    for (final InlayHintList list in _lists) {
      list.dispose();
    }
  }

  /// 1:1: `private static _getRangeAtPosition(model, position)`.
  ///
  /// Upstream prefers the word range, then the token at the offset (widening a
  /// single-character token to its leading/trailing neighbour when the offset
  /// sits on its edge). Without a tokenizer the whole line is one token, so
  /// the fallback is the whole line — the `nullTokenize` behaviour.
  static Range _getRangeAtPosition(
    Document model,
    Position position, {
    List<TokenSpan> Function(int lineNumber)? lineTokens,
  }) {
    final int line = position.lineNumber;
    final WordAtPosition? word = getWordAtPosition(model, position);
    if (word != null) {
      return Range(line, word.startColumn, line, word.endColumn);
    }
    final int lineLength = model.getLineLength(line);
    final int offset = (position.column - 1).clamp(0, lineLength);
    List<TokenSpan> tokens = lineTokens?.call(line) ?? const <TokenSpan>[];
    if (tokens.isEmpty) {
      tokens = <TokenSpan>[TokenSpan(0, lineLength)];
    }
    int idx = 0;
    for (int i = 0; i < tokens.length; i++) {
      idx = i;
      if (tokens[i].start <= offset && offset < tokens[i].end) break;
      if (offset <= tokens[i].start && i == 0) break;
    }
    int start = tokens[idx].start;
    int end = tokens[idx].end;
    if (end - start == 1) {
      if (start == offset && idx > 1) {
        start = tokens[idx - 1].start;
        end = tokens[idx - 1].end;
      } else if (end == offset && idx < tokens.length - 1) {
        start = tokens[idx + 1].start;
        end = tokens[idx + 1].end;
      }
    }
    return Range(line, start + 1, line, end + 1);
  }

  /// `model.validatePosition(position)` — `Document` has no such method, so the
  /// line is clamped to the model and the column to that line's max column.
  static Position _validatePosition(Document model, Position position) {
    final int lineCount = model.getLineCount();
    final int line = position.lineNumber.clamp(1, lineCount == 0 ? 1 : lineCount);
    final int maxColumn = model.getLineMaxColumn(line);
    return Position(line, position.column.clamp(1, maxColumn));
  }

}

/// One token span in a line (`ILineTokens` reduced to what the anchor fallback
/// needs). 0-based, half-open.
class TokenSpan {
  const TokenSpan(this.start, this.end);

  final int start;
  final int end;
}

class _ProviderList {
  const _ProviderList(this.list, this.provider);

  final InlayHintList list;
  final InlayHintProvider provider;
}

/// 1:1: `asCommandLink(command)` — `createCommandUri(id, ...args).toString()`.
///
/// `URI.from({scheme: 'command', path: commandId, query:
/// encodeURIComponent(JSON.stringify(args))})` becomes `command:` followed by
/// the command id, plus a `?` and the encoded arguments when any are supplied.
String asCommandLink(MonacoCommand command) {
  final String base = 'command:${command.id}';
  if (command.arguments.isEmpty) return base;
  return '$base?${Uri.encodeComponent(_jsonArguments(command.arguments))}';
}

String _jsonArguments(List<Object?> arguments) {
  final StringBuffer buffer = StringBuffer('[');
  for (int i = 0; i < arguments.length; i++) {
    if (i > 0) buffer.write(',');
    buffer.write(_jsonValue(arguments[i]));
  }
  buffer.write(']');
  return buffer.toString();
}

String _jsonValue(Object? value) {
  if (value == null) return 'null';
  if (value is num || value is bool) return value.toString();
  if (value is String) {
    final String escaped = value
        .replaceAll(r'\', r'\\')
        .replaceAll('"', r'\"')
        .replaceAll('\n', r'\n')
        .replaceAll('\r', r'\r')
        .replaceAll('\t', r'\t');
    return '"$escaped"';
  }
  if (value is List) return _jsonArguments(value.cast<Object?>());
  final String asText = value.toString();
  return _jsonValue(asText);
}

/// 1:1: `_installDblClickGesture` edit batch:
/// `hint.textEdits.map(edit => EditOperation.replace(Range.lift(edit.range),
/// edit.text))`.
///
/// `EditOperation.replace` leaves `forceMoveMarkers` off and the operation is
/// not an auto-whitespace edit nor a tracked op, so the four flags are
/// `false`. The host executes them as one `executeEdits('inlayHint.default')`
/// batch.
List<ValidAnnotatedEditOperation> inlayHintTextEditOperations(
    MonacoInlayHint hint) {
  return <ValidAnnotatedEditOperation>[
    for (final MonacoTextEdit edit in hint.textEdits)
      ValidAnnotatedEditOperation(
        null,
        edit.range,
        edit.newText.isEmpty ? null : edit.newText,
        false,
        false,
        false,
      ),
  ];
}

/// Inlay-hint providers and their feature service.
class InlayHintService {
  InlayHintService([LanguageFeatureRegistry<InlayHintProvider>? registry])
      : registry = registry ?? LanguageFeatureRegistry<InlayHintProvider>();

  final LanguageFeatureRegistry<InlayHintProvider> registry;

  /// Legacy merge: every matching provider is asked for the range and all
  /// non-null hints are concatenated in priority order.
  ///
  /// Kept byte-compatible with the pre-existing callers (the LSP binding and
  /// `SemiCodeEditor`); the upstream ordering/anchor rules live in
  /// [InlayHintsFragments.create], which sorts by position.
  Future<List<MonacoInlayHint>> provideHints({
    required MonacoEditorController controller,
    required Range range,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    final List<MonacoInlayHint> result = <MonacoInlayHint>[];
    // Upstream `provideInlayHints` walks `registry.ordered(model)`
    // (`inlayHints.ts:76`), i.e. candidate-scored selection
    // (`languageFeatureRegistry.ts:171-189`), not a language-id-only query.
    for (final InlayHintProvider provider in registry.providersForCandidate(
      controller.languageFeatureCandidate,
    )) {
      if (effectiveToken.isCancelled) break;
      final List<MonacoInlayHint>? hints = await _provide(provider,
          controller.model, range, effectiveToken);
      if (hints != null && !effectiveToken.isCancelled) {
        result.addAll(hints);
      }
    }
    return result;
  }

  /// 1:1: `InlayHintsFragments.create` for a controller's language.
  ///
  /// The session provider list is snapshotted up front, like upstream's
  /// `LanguageFeatureRegistry.ordered(model)`; [InlayHintsFragments.provider]
  /// reports which of them advertise change events.
  Future<InlayHintsFragments> provideFragments({
    required MonacoEditorController controller,
    required List<Range> ranges,
    CancellationToken? token,
    List<TokenSpan> Function(int lineNumber)? lineTokens,
  }) {
    return InlayHintsFragments.create(
      // Upstream `InlayHintsFragments.create` walks `registry.ordered(model)`
      // (`inlayHints.ts:76`): candidate-scored selection for the controller's
      // document, not the language-id-only `providersFor(languageId)`.
      providers: registry.providersForCandidate(
        controller.languageFeatureCandidate,
      ),
      model: controller.model,
      ranges: ranges,
      token: token,
      lineTokens: lineTokens,
    );
  }

  /// 1:1: `ResolvedInlayHints` — walks every fragment item and lets the owning
  /// provider fill in `tooltip` / `label` / `textEdits`.
  Future<void> resolveHints({
    required List<InlayHintItem> items,
    CancellationToken? token,
  }) async {
    final CancellationToken effectiveToken =
        token ?? (CancellationTokenSource()..token).token;
    for (final InlayHintItem item in items) {
      if (effectiveToken.isCancelled) break;
      await item.resolve(effectiveToken);
    }
  }

  /// 1:1: `InlayHintsController`'s per-session change subscription.
  ///
  /// The controller watches the providers returned by the fragments, ignoring
  /// events while an update is already scheduled
  /// (`if (!scheduler.isScheduled())`). The port forwards all of them to
  /// [listener]; the caller (the editor view) does the scheduling.
  ///
  /// The registry itself is also watched so providers registered later start
  /// notifying without a new provide pass.
  ///
  /// [candidate] selects the watched providers on the upstream path: the port
  /// mirrors `InlayHintsController._update` (`inlayHintsController.ts:189`
  /// `inlayHintsProvider.has(model)` then `:250-260` subscribing
  /// `provider.onDidChangeInlayHints` for the providers that gate let
  /// through), so a provider whose `pattern` / `globPattern` / `scheme`
  /// constraint does not match the document must not be watched. Callers
  /// without a document URI keep the legacy language-id-only selection by
  /// omitting it.
  MonacoDisposable listenForChanges({
    required String languageId,
    LanguageFeatureCandidate? candidate,
    required void Function() listener,
  }) {
    final List<StreamSubscription<void>> subscriptions =
        <StreamSubscription<void>>[];
    final Set<InlayHintProvider> watched = <InlayHintProvider>{};
    List<InlayHintProvider> select() => candidate == null
        ? registry.providersFor(languageId)
        : registry.providersForCandidate(candidate);
    void subscribeToChanges() {
      for (final InlayHintProvider provider in select()) {
        final Object candidate = provider;
        if (candidate is! InlayHintChangeProvider) continue;
        if (!watched.add(provider)) continue;
        subscriptions.add(
          candidate.onDidChangeInlayHints.listen((_) => listener()),
        );
      }
    }

    subscribeToChanges();
    final MonacoDisposable registryDisposable = registry.onDidChange(() {
      subscribeToChanges();
      listener();
    });
    bool disposed = false;
    return () {
      if (disposed) return;
      disposed = true;
      registryDisposable();
      for (final StreamSubscription<void> subscription in subscriptions) {
        subscription.cancel();
      }
      watched.clear();
    };
  }

  Future<List<MonacoInlayHint>?> _provide(
    InlayHintProvider provider,
    Document model,
    Range range,
    CancellationToken token,
  ) async {
    try {
      final Object candidate = provider;
      if (candidate is InlayHintListProvider) {
        final InlayHintList? list =
            await candidate.provideInlayHintList(model, range, token);
        if (list == null) return null;
        final List<MonacoInlayHint> hints = list.hints;
        list.dispose();
        return hints;
      }
      return await provider.provideInlayHints(model, range, token);
    } catch (_) {
      // `onUnexpectedExternalError`: isolate provider failures.
      return null;
    }
  }
}
