// Upstream-derived tests for the structural-diff language layer.
//
// Reference (VS Code `bfbf12b35b9`):
//
//   * `src/vs/editor/contrib/structuralDiff/common/structuralDiff.ts`
//     (`StructuralDiffs.compute`, `StructuralDiffs.TimeoutError`,
//     `validateStructuralDiff`, `clampRange`, `toValidRange`,
//     `containsChangedText`);
//   * `src/vs/editor/contrib/structuralDiff/test/common/structuralDiff.test.ts`
//     (533 lines) — the model for the cases below. The two
//     `renderer command disposes model references ...` cases test the
//     `_executeStructuralDiffProvider` command contribution; the command is not
//     ported yet (it needs `semi_code_editor.dart`), so those two cases are not
//     here;
//   * `src/vs/editor/common/languages.ts` (`StructuralDiff*` types,
//     `SymbolKind`);
//   * `src/vs/editor/common/languageFeatureRegistry.ts` for the
//     `ordered(model)` semantics.
//
// Deliberate adaptations of upstream expectations:
//
//   * Upstream model selector tests use URI *schemes* (`{ scheme: 'modified' }`
//     vs `'*'`); the port's `LanguageFeatureRegistry` selects by `LanguageId`
//     / pattern with an explicit priority (the port's counterpart of upstream's
//     selector score). The tests therefore give the original and modified
//     models distinct language ids and use `LanguageSelector.language` /
//     a `.*` pattern wildcard plus explicit priorities.
//   * Upstream `undefined` and `null` provider results are both `null` in Dart;
//     the "tries the next provider" test covers a synchronous and an async
//     `null` instead.
//   * The port has no `ITextEditorWorkerService` and no configuration service:
//     a recording text-diff computer stands in for the worker (it uses the
//     port's `DefaultLinesDiffComputer`, like upstream's mock does with
//     `linesDiffComputers.getDefault()`), and the raw
//     `diffEditor.maxComputationTime` value is passed directly. One extra test
//     exercises the real `DocumentDiffProvider` through
//     `structuralDiffTextDiffComputer`.
//   * Upstream `onUnexpectedExternalError` is `StructuralDiffs.onUnexpectedError`
//     in the port (installed/restored by the tests).
//   * Upstream tests inject ill-typed values (`detail: 1`, `isIncomplete:
//     'false'`, `originalItem: null`, ...) through `as unknown as`. The Dart
//     classes type those fields, so those cases cannot be constructed; the
//     cases that remain test all runtime-validatable rules (ids, items,
//     ranges, selection ranges, parents, text-change references, coverage
//     containment/emptiness/overlap/completeness, kind, classification, tag,
//     file root).
//   * Upstream disposes models; the port's `Document` has no disposal event, so
//     `StructuralDiffModel.addChangeListener` is the seam that simulates it
//     (the helper marks the model disposed, disposes the document and fires the
//     model listeners, like upstream's `original.dispose()` cancelling the
//     provider token).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/monaco_editor.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computer.dart';
import 'package:semi_design_flutter/src/monaco/diff/lines_diff_computers.dart';
import 'package:semi_design_flutter/src/monaco/diff/range_mapping.dart';
import 'package:semi_design_flutter/src/monaco/editor_view/text_model.dart'
    show TextModel;

/// Provider contract test helper (upstream tests use object literals).
class _FnProvider implements StructuralDiffProvider {
  _FnProvider(this._provide);

  final FutureOr<StructuralDiff?> Function(
    StructuralDiffModel originalModel,
    StructuralDiffModel modifiedModel,
    StructuralDiffContext context,
    CancellationToken token,
  )
  _provide;

  @override
  FutureOr<StructuralDiff?> provideStructuralDiff(
    StructuralDiffModel originalModel,
    StructuralDiffModel modifiedModel,
    StructuralDiffContext context,
    CancellationToken token,
  ) => _provide(originalModel, modifiedModel, context, token);
}

const Object _unset = Object();

List<int> _rangeShape(IRange range) => <int>[
  range.startLineNumber,
  range.startColumn,
  range.endLineNumber,
  range.endColumn,
];

Object? _itemShape(StructuralDiffItem? item) => item == null
    ? null
    : <String, Object?>{
        'name': item.name,
        'detail': item.detail,
        'kind': item.kind,
        'range': _rangeShape(item.range),
        'selectionRange': item.selectionRange == null
            ? null
            : _rangeShape(item.selectionRange!),
      };

Object? _coverageShape(StructuralDiffCoverage coverage) => <String, Object?>{
  'textChangeIndex': coverage.textChangeIndex,
  'range': _rangeShape(coverage.range),
  'classification': coverage.classification,
  'tags': coverage.tags == null ? null : List<int>.of(coverage.tags!),
};

Object? _nodeShape(StructuralDiffNode node) => <String, Object?>{
  'id': node.id,
  'originalItem': _itemShape(node.originalItem),
  'modifiedItem': _itemShape(node.modifiedItem),
  'originalChanges': <Object?>[
    for (final StructuralDiffCoverage change in node.originalChanges)
      _coverageShape(change),
  ],
  'modifiedChanges': <Object?>[
    for (final StructuralDiffCoverage change in node.modifiedChanges)
      _coverageShape(change),
  ],
  'children': <Object?>[
    for (final StructuralDiffNode child in node.children) _nodeShape(child),
  ],
};

Object? _contextShape(StructuralDiffContext context) => <Object?>[
  for (final DiffTextChange change in context.changes)
    <String, Object?>{
      'originalRange': _rangeShape(change.originalRange),
      'modifiedRange': _rangeShape(change.modifiedRange),
    },
];

String _messageOf(Object error) =>
    error is StructuralDiffValidationError ? error.message : error.toString();

StructuralDiffItem _copyItem(
  StructuralDiffItem item, {
  Object? name = _unset,
  Object? detail = _unset,
  Object? kind = _unset,
  Object? range = _unset,
  Object? selectionRange = _unset,
}) => StructuralDiffItem(
  name: identical(name, _unset) ? item.name : name as String,
  detail: identical(detail, _unset) ? item.detail : detail as String?,
  kind: identical(kind, _unset) ? item.kind : kind as String,
  range: identical(range, _unset) ? item.range : range as IRange,
  selectionRange: identical(selectionRange, _unset)
      ? item.selectionRange
      : selectionRange as IRange?,
);

StructuralDiffCoverage _copyCoverage(
  StructuralDiffCoverage coverage, {
  Object? textChangeIndex = _unset,
  Object? range = _unset,
  Object? classification = _unset,
  Object? tags = _unset,
}) => StructuralDiffCoverage(
  textChangeIndex: identical(textChangeIndex, _unset)
      ? coverage.textChangeIndex
      : textChangeIndex as int,
  range: identical(range, _unset) ? coverage.range : range as IRange,
  classification: identical(classification, _unset)
      ? coverage.classification
      : classification as int,
  tags: identical(tags, _unset) ? coverage.tags : tags as List<int>?,
);

StructuralDiffNode _copyNode(
  StructuralDiffNode node, {
  Object? id = _unset,
  Object? originalItem = _unset,
  Object? modifiedItem = _unset,
  Object? originalChanges = _unset,
  Object? modifiedChanges = _unset,
  Object? children = _unset,
}) => StructuralDiffNode(
  id: identical(id, _unset) ? node.id : id as String,
  originalItem: identical(originalItem, _unset)
      ? node.originalItem
      : originalItem as StructuralDiffItem?,
  modifiedItem: identical(modifiedItem, _unset)
      ? node.modifiedItem
      : modifiedItem as StructuralDiffItem?,
  originalChanges: identical(originalChanges, _unset)
      ? node.originalChanges
      : originalChanges as List<StructuralDiffCoverage>,
  modifiedChanges: identical(modifiedChanges, _unset)
      ? node.modifiedChanges
      : modifiedChanges as List<StructuralDiffCoverage>,
  children: identical(children, _unset)
      ? node.children
      : children as List<StructuralDiffNode>,
);

void main() {
  group('Structural diff', () {
    late Document originalDocument;
    late Document modifiedDocument;
    late StructuralDiffModel original;
    late StructuralDiffModel modified;
    late bool originalDisposed;
    late bool modifiedDisposed;
    late List<void Function()> originalModelListeners;
    late List<void Function()> modifiedModelListeners;
    late LanguageFeatureRegistry<StructuralDiffProvider> registry;
    late int computations;
    late List<int> textDiffTimeBudgets;
    late StructuralDiffTextDiffComputer textDiffComputer;
    Object? maxComputationTimeSetting;
    bool textDiffUnavailable = false;
    bool forceTextDiffTimeout = false;
    Future<DocumentDiff?> Function(
      StructuralDiffModel originalModel,
      StructuralDiffModel modifiedModel,
      IDocumentDiffProviderOptions options,
      CancellationToken token,
    )?
    textDiffInterceptor;

    final CancellationToken neverCancelled = CancellationTokenSource().token;
    final LanguageSelector wildcard = LanguageSelector.pattern(RegExp(r'.*'));

    setUp(() {
      originalDocument = Document.create('const value = 1;\n');
      modifiedDocument = Document.create('const value = 2;\n');
      originalDisposed = false;
      modifiedDisposed = false;
      originalModelListeners = <void Function()>[];
      modifiedModelListeners = <void Function()>[];
      original = StructuralDiffModel(
        id: 'original:/file.ts',
        document: originalDocument,
        languageId: 'original-language',
        isDisposed: () => originalDisposed,
        addChangeListener: (void Function() listener) {
          originalModelListeners.add(listener);
          return () => originalModelListeners.remove(listener);
        },
      );
      modified = StructuralDiffModel(
        id: 'modified:/file.ts',
        document: modifiedDocument,
        languageId: 'modified-language',
        isDisposed: () => modifiedDisposed,
        addChangeListener: (void Function() listener) {
          modifiedModelListeners.add(listener);
          return () => modifiedModelListeners.remove(listener);
        },
      );
      registry = LanguageFeatureRegistry<StructuralDiffProvider>();
      computations = 0;
      textDiffTimeBudgets = <int>[];
      maxComputationTimeSetting = null;
      textDiffUnavailable = false;
      forceTextDiffTimeout = false;
      textDiffInterceptor = null;

      textDiffComputer =
          (
            StructuralDiffModel originalModel,
            StructuralDiffModel modifiedModel,
            IDocumentDiffProviderOptions options,
            CancellationToken token,
          ) async {
            computations++;
            textDiffTimeBudgets.add(options.maxComputationTimeMs);
            // Upstream's mock asserts the worker receives the two model URIs
            // and exactly { ignoreTrimWhitespace: false, computeMoves: false }
            // besides maxComputationTimeMs (structuralDiff.ts:86-90).
            expect(identical(originalModel, original), isTrue);
            expect(identical(modifiedModel, modified), isTrue);
            expect(originalModel.id, 'original:/file.ts');
            expect(modifiedModel.id, 'modified:/file.ts');
            expect(options.ignoreTrimWhitespace, isFalse);
            expect(options.computeMoves, isFalse);
            expect(options.extendToSubwords, isFalse);
            if (textDiffInterceptor != null) {
              return textDiffInterceptor!(
                originalModel,
                modifiedModel,
                options,
                token,
              );
            }
            if (textDiffUnavailable) return null;
            if (forceTextDiffTimeout) {
              return const DocumentDiff(
                identical: false,
                quitEarly: true,
                changes: <DetailedLineRangeMapping>[],
                moves: <MovedText>[],
              );
            }
            final LinesDiff result = LinesDiffComputers.getDefault()
                .computeDiff(
                  originalDocument.getLinesContent(),
                  modifiedDocument.getLinesContent(),
                  ILinesDiffComputerOptions(
                    ignoreTrimWhitespace: options.ignoreTrimWhitespace,
                    maxComputationTimeMs: options.maxComputationTimeMs,
                    computeMoves: options.computeMoves,
                  ),
                );
            return DocumentDiff(
              identical:
                  originalDocument.getValue() == modifiedDocument.getValue(),
              quitEarly: result.hitTimeout,
              changes: result.changes,
              moves: result.moves,
            );
          };
    });

    Future<StructuralDiffResult?> compute({
      CancellationToken? token,
      void Function(Object error)? onProviderError,
    }) => StructuralDiffs.compute(
      textDiffComputer,
      maxComputationTimeSetting,
      registry,
      original,
      modified,
      token ?? neverCancelled,
      onProviderError: onProviderError,
    );

    MonacoDisposable register(
      FutureOr<StructuralDiff?> Function(
        StructuralDiffModel originalModel,
        StructuralDiffModel modifiedModel,
        StructuralDiffContext context,
        CancellationToken token,
      )
      provide, {
      LanguageSelector? selector,
      int priority = 0,
    }) => registry.register(
      selector: selector ?? wildcard,
      provider: _FnProvider(provide),
      priority: priority,
    );

    void fireOriginalModelChange() {
      for (final void Function() listener in List<void Function()>.of(
        originalModelListeners,
      )) {
        listener();
      }
    }

    void fireModifiedModelChange() {
      for (final void Function() listener in List<void Function()>.of(
        modifiedModelListeners,
      )) {
        listener();
      }
    }

    void disposeOriginalModel() {
      originalDisposed = true;
      originalDocument.dispose();
      fireOriginalModelChange();
    }

    void disposeModifiedModel() {
      modifiedDisposed = true;
      modifiedDocument.dispose();
      fireModifiedModelChange();
    }

    /// Upstream test helper `createResult(context)`.
    StructuralDiff createResult(StructuralDiffContext context) {
      return StructuralDiff(
        root: StructuralDiffNode(
          id: 'file',
          originalItem: StructuralDiffItem(
            name: 'file.ts',
            kind: 'file',
            range: originalDocument.getFullModelRange(),
          ),
          modifiedItem: StructuralDiffItem(
            name: 'file.ts',
            kind: 'file',
            range: modifiedDocument.getFullModelRange(),
          ),
          originalChanges: <StructuralDiffCoverage>[
            for (
              int textChangeIndex = 0;
              textChangeIndex < context.changes.length;
              textChangeIndex++
            )
              if (!Range.isEmpty(
                context.changes[textChangeIndex].originalRange,
              ))
                StructuralDiffCoverage(
                  textChangeIndex: textChangeIndex,
                  range: context.changes[textChangeIndex].originalRange,
                  classification: StructuralDiffClassification.other,
                ),
          ],
          modifiedChanges: <StructuralDiffCoverage>[
            for (
              int textChangeIndex = 0;
              textChangeIndex < context.changes.length;
              textChangeIndex++
            )
              if (!Range.isEmpty(
                context.changes[textChangeIndex].modifiedRange,
              ))
                StructuralDiffCoverage(
                  textChangeIndex: textChangeIndex,
                  range: context.changes[textChangeIndex].modifiedRange,
                  classification: StructuralDiffClassification.other,
                ),
          ],
          children: const <StructuralDiffNode>[],
        ),
        isIncomplete: false,
      );
    }

    test('computes paired character changes and selects using the modified '
        'model', () async {
      final List<String> calls = <String>[];
      StructuralDiffContext? context;
      register(
        (o, m, value, _) {
          expect(identical(o, original), isTrue);
          expect(identical(m, modified), isTrue);
          calls.add('modified');
          context = value;
          return createResult(value);
        },
        selector: const LanguageSelector.language('modified-language'),
        priority: 2,
      );
      register(
        (o, m, value, _) =>
            throw StateError('Must not select using the original model'),
        selector: const LanguageSelector.language('original-language'),
        priority: 3,
      );
      register((o, m, value, _) {
        calls.add('wildcard');
        return null;
      }, priority: 1);

      final StructuralDiffResult? result = await compute();
      final StructuralDiffContext expectedContext = StructuralDiffContext(
        changes: <DiffTextChange>[
          DiffTextChange(
            originalRange: Range(1, 15, 1, 16),
            modifiedRange: Range(1, 15, 1, 16),
          ),
        ],
      );
      expect(calls, <String>['modified']);
      expect(context, isNotNull);
      expect(_contextShape(context!), _contextShape(expectedContext));
      expect(result, isNotNull);
      expect(identical(result!.context, context), isTrue);
      expect(result.isIncomplete, isFalse);
      expect(
        _nodeShape(result.root),
        _nodeShape(createResult(expectedContext).root),
      );
    });

    for (final (label, FutureOr<StructuralDiff?> Function() decline)
        in <(String, FutureOr<StructuralDiff?> Function())>[
          ('a synchronous null', () => null),
          ('a Future resolving to null', () async => null),
        ]) {
      test('tries the next provider after $label', () async {
        final List<String> calls = <String>[];
        register((o, m, context, _) {
          calls.add('fallback');
          return createResult(context);
        });
        register(
          (o, m, context, _) {
            calls.add('declined');
            return decline();
          },
          selector: const LanguageSelector.language('modified-language'),
          // Candidate-path scale: `_effectiveScore` compares an explicit
          // priority against the upstream selector score (10 for an exact
          // `language`), so a "tried first" registration must exceed 10 —
          // `priority: 2` would now rank after the default wildcard
          // registration (the semantics waves176/177 blessed in
          // `completion_candidate_selector_test.dart`).
          priority: 99,
        );

        final StructuralDiffResult? result = await compute();
        expect(calls, <String>['declined', 'fallback']);
        expect(result, isNotNull);
      });
    }

    test('reports provider errors, also to the caller, and tries the next '
        'provider', () async {
      final StateError failure = StateError('Provider failed');
      final List<Object> errors = <Object>[];
      final List<Object> providerErrors = <Object>[];
      final void Function(Object)? previous = StructuralDiffs.onUnexpectedError;
      StructuralDiffs.onUnexpectedError = errors.add;
      try {
        register((o, m, context, _) => createResult(context));
        register(
          (o, m, context, _) => throw failure,
          selector: const LanguageSelector.language('modified-language'),
          // See above: an explicit priority must exceed the selector score
          // (10) to be tried before the default registration.
          priority: 99,
        );
        final StructuralDiffResult? result = await compute(
          onProviderError: providerErrors.add,
        );
        expect(errors, <Object>[failure]);
        expect(providerErrors, <Object>[failure]);
        expect(result, isNotNull);
      } finally {
        StructuralDiffs.onUnexpectedError = previous;
      }
    });

    test('reports a result that violates the provider contract and tries the '
        'next provider', () async {
      final List<String> errors = <String>[];
      final void Function(Object)? previous = StructuralDiffs.onUnexpectedError;
      StructuralDiffs.onUnexpectedError = (Object error) =>
          errors.add(_messageOf(error));
      try {
        register((o, m, context, _) => createResult(context));
        register(
          (o, m, context, _) {
            final StructuralDiff result = createResult(context);
            return StructuralDiff(
              root: _copyNode(
                result.root,
                children: <StructuralDiffNode>[result.root],
              ),
              isIncomplete: false,
            );
          },
          selector: const LanguageSelector.language('modified-language'),
          // See above: an explicit priority must exceed the selector score
          // (10) to be tried before the default registration.
          priority: 99,
        );
        final StructuralDiffResult? result = await compute();
        expect(errors, <String>[
          "Invalid structural diff: node 'file' must have an identifier that "
              'is unique within the result',
        ]);
        expect(result, isNotNull);
      } finally {
        StructuralDiffs.onUnexpectedError = previous;
      }
    });

    test('accepts valid results and describes the first violation of the '
        'provider contract', () async {
      StructuralDiffItem item(
        String name,
        String kind,
        IRange range, [
        IRange? selectionRange,
      ]) => StructuralDiffItem(
        name: name,
        kind: kind,
        range: range,
        selectionRange: selectionRange,
      );
      final StructuralDiffCoverage coverage = StructuralDiffCoverage(
        textChangeIndex: 0,
        range: Range(1, 15, 1, 16),
        classification: StructuralDiffClassification.implementation,
        tags: <int>[StructuralDiffTag.test],
      );
      final StructuralDiffNode inner = StructuralDiffNode(
        id: 'inner',
        originalItem: item(
          'value',
          'variable',
          Range(1, 7, 1, 16),
          Range(1, 7, 1, 12),
        ),
        modifiedItem: item(
          'value',
          'variable',
          Range(1, 7, 1, 16),
          Range(1, 7, 1, 12),
        ),
        originalChanges: <StructuralDiffCoverage>[coverage],
        modifiedChanges: <StructuralDiffCoverage>[coverage],
        children: const <StructuralDiffNode>[],
      );
      final StructuralDiffNode outer = StructuralDiffNode(
        id: 'outer',
        originalItem: item('statement', 'variable', Range(1, 1, 1, 17)),
        modifiedItem: item('statement', 'variable', Range(1, 1, 1, 17)),
        originalChanges: const <StructuralDiffCoverage>[],
        modifiedChanges: const <StructuralDiffCoverage>[],
        children: <StructuralDiffNode>[inner],
      );
      final StructuralDiff valid = StructuralDiff(
        root: StructuralDiffNode(
          id: 'file',
          originalItem: item(
            'file.ts',
            'file',
            originalDocument.getFullModelRange(),
          ),
          modifiedItem: item(
            'file.ts',
            'file',
            modifiedDocument.getFullModelRange(),
          ),
          originalChanges: const <StructuralDiffCoverage>[],
          modifiedChanges: const <StructuralDiffCoverage>[],
          children: <StructuralDiffNode>[outer],
        ),
        isIncomplete: false,
      );
      StructuralDiff withRoot({
        Object? originalItem = _unset,
        Object? modifiedItem = _unset,
      }) => StructuralDiff(
        root: _copyNode(
          valid.root,
          originalItem: originalItem,
          modifiedItem: modifiedItem,
        ),
        isIncomplete: false,
      );
      StructuralDiff withOuter({
        Object? originalItem = _unset,
        Object? modifiedItem = _unset,
        Object? originalChanges = _unset,
        Object? modifiedChanges = _unset,
        Object? children = _unset,
      }) => StructuralDiff(
        root: _copyNode(
          valid.root,
          children: <StructuralDiffNode>[
            _copyNode(
              outer,
              originalItem: originalItem,
              modifiedItem: modifiedItem,
              originalChanges: originalChanges,
              modifiedChanges: modifiedChanges,
              children: children,
            ),
          ],
        ),
        isIncomplete: false,
      );
      StructuralDiff withInner({
        Object? id = _unset,
        Object? originalItem = _unset,
        Object? modifiedItem = _unset,
        Object? originalChanges = _unset,
        Object? modifiedChanges = _unset,
      }) => withOuter(
        children: <StructuralDiffNode>[
          _copyNode(
            inner,
            id: id,
            originalItem: originalItem,
            modifiedItem: modifiedItem,
            originalChanges: originalChanges,
            modifiedChanges: modifiedChanges,
          ),
        ],
      );
      StructuralDiff incomplete(StructuralDiff diff) =>
          StructuralDiff(root: diff.root, isIncomplete: true);
      String problem(String id, String text) =>
          "Invalid structural diff: node '$id' $text";

      final List<(String, StructuralDiff, String)>
      cases = <(String, StructuralDiff, String)>[
        ('valid', valid, 'valid'),
        (
          'incomplete results may omit coverage',
          incomplete(
            withInner(
              originalChanges: const <StructuralDiffCoverage>[],
              modifiedChanges: const <StructuralDiffCoverage>[],
            ),
          ),
          'valid',
        ),
        (
          'complete result without coverage of a change',
          withInner(modifiedChanges: const <StructuralDiffCoverage>[]),
          'Invalid structural diff: the modified side of text change 0 '
              'is not completely covered, although the result is not '
              'marked as incomplete',
        ),
        (
          'duplicate id',
          withInner(id: 'outer'),
          problem(
            'outer',
            'must have an identifier that is unique within the result',
          ),
        ),
        (
          'no item',
          withInner(
            originalItem: null,
            modifiedItem: null,
            originalChanges: const <StructuralDiffCoverage>[],
            modifiedChanges: const <StructuralDiffCoverage>[],
          ),
          problem('inner', 'must have an original or a modified item'),
        ),
        (
          'node without changed text',
          withOuter(
            children: <StructuralDiffNode>[
              inner,
              StructuralDiffNode(
                id: 'unchanged',
                originalItem: item('value', 'variable', Range(1, 7, 1, 15)),
                modifiedItem: item('value', 'variable', Range(1, 7, 1, 15)),
                originalChanges: const <StructuralDiffCoverage>[],
                modifiedChanges: const <StructuralDiffCoverage>[],
                children: const <StructuralDiffNode>[],
              ),
            ],
          ),
          problem(
            'unchanged',
            'contains no changed text, so it must be omitted',
          ),
        ),
        (
          'changed text whose changes an ancestor owns',
          withOuter(
            originalChanges: <StructuralDiffCoverage>[coverage],
            modifiedChanges: <StructuralDiffCoverage>[coverage],
            children: <StructuralDiffNode>[
              _copyNode(
                inner,
                originalChanges: const <StructuralDiffCoverage>[],
                modifiedChanges: const <StructuralDiffCoverage>[],
              ),
            ],
          ),
          'valid',
        ),
        (
          'changes without item',
          withInner(originalItem: null),
          problem('inner', 'has original changes but no original item'),
        ),
        (
          'unknown kind',
          withInner(
            modifiedItem: _copyItem(inner.modifiedItem!, kind: 'bogus'),
          ),
          problem('inner', 'has an invalid modified item name, detail or kind'),
        ),
        (
          'range outside the document',
          withInner(
            originalItem: _copyItem(
              inner.originalItem!,
              range: Range(1, 7, 9, 1),
            ),
          ),
          problem('inner', 'has a range outside the original document'),
        ),
        (
          'selection outside the item',
          withInner(
            modifiedItem: _copyItem(
              inner.modifiedItem!,
              selectionRange: Range(2, 1, 2, 1),
            ),
          ),
          problem(
            'inner',
            'has a selection range in the modified document that is '
                'invalid or not contained in the item range',
          ),
        ),
        (
          'item outside its parent',
          withInner(
            modifiedItem: _copyItem(
              inner.modifiedItem!,
              range: Range(2, 1, 2, 1),
              selectionRange: null,
            ),
          ),
          problem(
            'inner',
            'has an item in the modified document that is not contained '
                'in its parent',
          ),
        ),
        (
          'parent missing on a side',
          withOuter(originalItem: null),
          problem(
            'inner',
            'has an item in the original document that is not contained '
                'in its parent',
          ),
        ),
        (
          'unknown text change',
          withInner(
            modifiedChanges: <StructuralDiffCoverage>[
              _copyCoverage(coverage, textChangeIndex: 1),
            ],
          ),
          problem(
            'inner',
            'has modified changes that refer to a text change that does '
                'not exist',
          ),
        ),
        (
          'coverage outside its text change',
          withInner(
            originalChanges: <StructuralDiffCoverage>[
              _copyCoverage(coverage, range: Range(1, 10, 1, 12)),
            ],
          ),
          problem(
            'inner',
            'has original changes with a range that is empty, invalid or '
                'not contained in its text change',
          ),
        ),
        (
          'coverage outside its item',
          withInner(
            originalItem: _copyItem(
              inner.originalItem!,
              range: Range(1, 7, 1, 12),
            ),
          ),
          problem(
            'inner',
            'has original changes that are not contained in its original '
                'item',
          ),
        ),
        (
          'empty coverage',
          withInner(
            originalChanges: <StructuralDiffCoverage>[
              _copyCoverage(coverage, range: Range(1, 15, 1, 15)),
            ],
          ),
          problem(
            'inner',
            'has original changes with a range that is empty, invalid or '
                'not contained in its text change',
          ),
        ),
        (
          'unknown classification',
          withInner(
            modifiedChanges: <StructuralDiffCoverage>[
              _copyCoverage(coverage, classification: 99),
            ],
          ),
          problem(
            'inner',
            'has modified changes with an invalid classification or tag',
          ),
        ),
        (
          'unknown tag',
          withInner(
            originalChanges: <StructuralDiffCoverage>[
              _copyCoverage(coverage, tags: <int>[99]),
            ],
          ),
          problem(
            'inner',
            'has original changes with an invalid classification or tag',
          ),
        ),
        (
          'overlapping coverage of ancestor and descendant',
          withOuter(modifiedChanges: <StructuralDiffCoverage>[coverage]),
          'Invalid structural diff: modified changes [1,15 -> 1,16] and '
              '[1,15 -> 1,16] overlap',
        ),
        (
          'root that is not a file',
          withRoot(
            modifiedItem: _copyItem(valid.root.modifiedItem!, kind: 'class'),
          ),
          problem('file', 'must be a file on both sides'),
        ),
        (
          'root that does not cover its document',
          withRoot(
            originalItem: _copyItem(
              valid.root.originalItem!,
              range: Range(1, 1, 1, 17),
            ),
          ),
          problem('file', 'must cover the complete original document'),
        ),
      ];

      // Upstream cases intentionally not constructible in Dart (typed fields):
      //   'incompleteness that is not a boolean' (`isIncomplete: 'false'`),
      //   'item that is not an object' (`originalItem: null as ...` — a null
      //   item means "absent" here),
      //   'detail that is not a string' (`detail: 1`),
      //   'selection that is not a range' (`selectionRange: null` — absent).
      List<String> reported = <String>[];
      final void Function(Object)? previous = StructuralDiffs.onUnexpectedError;
      StructuralDiffs.onUnexpectedError = (Object error) =>
          reported.add(_messageOf(error));
      try {
        final List<(String, String)> outcomes = <(String, String)>[];
        for (final (String name, StructuralDiff result, String _) in cases) {
          reported = <String>[];
          final MonacoDisposable registration = register(
            (o, m, context, _) => result,
          );
          try {
            outcomes.add((
              name,
              (await compute()) != null ? 'valid' : reported.join('\n'),
            ));
          } finally {
            registration();
          }
        }
        expect(outcomes, <(String, String)>[
          for (final (String name, _, String expected) in cases)
            (name, expected),
        ]);
      } finally {
        StructuralDiffs.onUnexpectedError = previous;
      }
    });

    test('accepts a complete result only if it covers each text change '
        'without gaps', () async {
      originalDocument.setValue('const value = 123;\n');
      modifiedDocument.setValue('const value = 456;\n');
      StructuralDiffContext? context;
      List<IRange> originalRanges = <IRange>[];
      register((o, m, value, _) {
        context = value;
        final StructuralDiff result = createResult(value);
        return StructuralDiff(
          root: _copyNode(
            result.root,
            originalChanges: <StructuralDiffCoverage>[
              for (final IRange range in originalRanges)
                StructuralDiffCoverage(
                  textChangeIndex: 0,
                  range: range,
                  classification: StructuralDiffClassification.other,
                ),
            ],
          ),
          isIncomplete: false,
        );
      });
      final List<String> reported = <String>[];
      final void Function(Object)? previous = StructuralDiffs.onUnexpectedError;
      StructuralDiffs.onUnexpectedError = (Object error) =>
          reported.add(_messageOf(error));
      try {
        final List<bool> accepted = <bool>[];
        for (final List<IRange> ranges in <List<IRange>>[
          <IRange>[Range(1, 16, 1, 18), Range(1, 15, 1, 16)],
          <IRange>[Range(1, 15, 1, 16), Range(1, 17, 1, 18)],
        ]) {
          originalRanges = ranges;
          accepted.add((await compute()) != null);
        }
        expect(_contextShape(context!), <Object?>[
          <String, Object?>{
            'originalRange': <int>[1, 15, 1, 18],
            'modifiedRange': <int>[1, 15, 1, 18],
          },
        ]);
        expect(accepted, <bool>[true, false]);
        expect(reported, <String>[
          'Invalid structural diff: the original side of text change 0 is '
              'not completely covered, although the result is not marked as '
              'incomplete',
        ]);
      } finally {
        StructuralDiffs.onUnexpectedError = previous;
      }
    });

    test('accepts a partial result without merging providers', () async {
      register(
        (o, m, context, _) => throw StateError('Must not merge results'),
      );
      register(
        (o, m, context, _) => StructuralDiff(
          root: createResult(context).root,
          isIncomplete: true,
        ),
        selector: const LanguageSelector.language('modified-language'),
        priority: 2,
      );
      expect((await compute())?.isIncomplete, isTrue);
    });

    test('does not compute a text diff when no provider matches', () async {
      register(
        (o, m, context, _) => throw StateError('Must not be called'),
        selector: const LanguageSelector.language('some-other-language'),
      );
      expect(await compute(), isNull);
      expect(computations, 0);
    });

    test('supplies an empty change list for identical documents', () async {
      modifiedDocument.setValue(originalDocument.getValue());
      StructuralDiffContext? context;
      register((o, m, value, _) {
        expect(value.changes, isEmpty);
        context = value;
        return createResult(value);
      });
      final StructuralDiffResult? result = await compute();
      expect(context, isNotNull);
      expect(result, isNotNull);
      expect(result!.context.changes, isEmpty);
      expect(result.isIncomplete, isFalse);
      expect(
        _nodeShape(result.root),
        _nodeShape(createResult(StructuralDiffContext(changes: [])).root),
      );
    });

    test('rejects children for identical documents, even in an incomplete '
        'result', () async {
      modifiedDocument.setValue(originalDocument.getValue());
      final List<String> errors = <String>[];
      final void Function(Object)? previous = StructuralDiffs.onUnexpectedError;
      StructuralDiffs.onUnexpectedError = (Object error) =>
          errors.add(_messageOf(error));
      try {
        register((o, m, context, _) {
          final StructuralDiffNode root = createResult(context).root;
          return StructuralDiff(
            root: _copyNode(
              root,
              children: <StructuralDiffNode>[_copyNode(root, id: 'child')],
            ),
            isIncomplete: true,
          );
        });
        final StructuralDiffResult? result = await compute();
        expect(errors, <String>[
          "Invalid structural diff: node 'child' contains no changed text, "
              'so it must be omitted',
        ]);
        expect(result, isNull);
      } finally {
        StructuralDiffs.onUnexpectedError = previous;
      }
    });

    test('accepts a node that contains only a later text change', () async {
      originalDocument.setValue('const a = 1;\nconst b = 1;\n');
      modifiedDocument.setValue('const a = 2;\nconst b = 2;\n');
      register((o, m, context, _) {
        final StructuralDiffNode root = createResult(context).root;
        final StructuralDiffItem item = StructuralDiffItem(
          name: 'b',
          kind: 'variable',
          range: Range(2, 1, 2, 13),
        );
        return StructuralDiff(
          root: _copyNode(
            root,
            children: <StructuralDiffNode>[
              StructuralDiffNode(
                id: 'b',
                originalItem: item,
                modifiedItem: item,
              ),
            ],
          ),
          isIncomplete: false,
        );
      });
      final StructuralDiffResult? result = await compute();
      expect(result, isNotNull);
      expect(result!.context.changes, hasLength(2));
      expect(
        result.root.children.map((StructuralDiffNode child) => child.id),
        <String>['b'],
      );
    });

    for (final (String originalText, String modifiedText) in <(String, String)>[
      ('', 'new text'),
      ('old text', ''),
      ('a', 'a\nb'),
      ('a\nb', 'a'),
      ('a\n', 'a'),
      ('const value = 1;', 'const value = 2;'),
    ]) {
      test('keeps insertion, deletion and EOF ranges valid: '
          '${<String>[originalText, modifiedText]}', () async {
        originalDocument.setValue(originalText);
        modifiedDocument.setValue(modifiedText);
        // A model-level view used only to check ranges the way upstream's
        // `original.validateRange(change.originalRange)` does.
        final TextModel originalTextModel = TextModel.wrap(originalDocument);
        final TextModel modifiedTextModel = TextModel.wrap(modifiedDocument);
        register((o, m, context, _) {
          for (final DiffTextChange change in context.changes) {
            expect(
              _rangeShape(change.originalRange),
              _rangeShape(
                originalTextModel.validateRange(change.originalRange),
              ),
            );
            expect(
              _rangeShape(change.modifiedRange),
              _rangeShape(
                modifiedTextModel.validateRange(change.modifiedRange),
              ),
            );
            expect(
              Range.isEmpty(change.originalRange) &&
                  Range.isEmpty(change.modifiedRange),
              isFalse,
            );
          }
          expect(context.changes, isNotEmpty);
          return createResult(context);
        });
        expect(await compute(), isNotNull);
      });
    }

    for (final (name, originalText, modifiedText, originalRange, modifiedRange)
        in <(String, String, String, Range, Range)>[
          // The text diff compares UTF-16 code units, so it keeps the high
          // surrogate of the first and the low surrogate of the last
          // character (upstream structuralDiff.test.ts:393-411).
          (
            'an insertion',
            '\uD83D\uDE00',
            '\uD83D\uDE01\uD83E\uDE00',
            Range(1, 2, 1, 2),
            Range(1, 2, 1, 4),
          ),
          (
            'a deletion',
            '\uD83D\uDE01\uD83E\uDE00',
            '\uD83D\uDE00',
            Range(1, 2, 1, 4),
            Range(1, 2, 1, 2),
          ),
        ]) {
      test('supplies $name within surrogate pairs unchanged and accepts '
          'results that cover it', () async {
        originalDocument.setValue(originalText);
        modifiedDocument.setValue(modifiedText);
        StructuralDiffContext? context;
        register((o, m, value, _) {
          context = value;
          return createResult(value);
        });
        expect(await compute(), isNotNull);
        expect(_contextShape(context!), <Object?>[
          <String, Object?>{
            'originalRange': _rangeShape(originalRange),
            'modifiedRange': _rangeShape(modifiedRange),
          },
        ]);
      });
    }

    for (final bool unavailable in <bool>[true, false]) {
      test('rejects ${unavailable ? 'unavailable' : 'incomplete'} text '
          'diffs', () async {
        if (unavailable) {
          textDiffUnavailable = true;
        } else {
          forceTextDiffTimeout = true;
        }
        register(
          (o, m, context, _) =>
              throw StateError('Must not classify an unavailable text diff'),
        );
        if (unavailable) {
          await expectLater(
            compute(),
            throwsA(
              predicate(
                (Object? error) => error.toString().contains(
                  'Cannot compute a structural diff without a '
                  'complete text diff',
                ),
              ),
            ),
          );
        } else {
          await expectLater(
            compute(),
            throwsA(isA<StructuralDiffTimeoutError>()),
          );
        }
      });
    }

    for (final (Object? setting, int expected) in <(Object?, int)>[
      (null, 5000),
      (1234, 1234),
      (0, 0),
      ('nonsense', 5000),
    ]) {
      test('limits the text diff to $expected ms when '
          'diffEditor.maxComputationTime is $setting', () async {
        maxComputationTimeSetting = setting;
        register((o, m, context, _) => createResult(context));
        expect(await compute(), isNotNull);
        expect(textDiffTimeBudgets, <int>[expected]);
      });
    }

    test('clamps diffEditor.maxComputationTime like upstream clampedInt', () {
      // Upstream `clampedInt(value, 5000, 0, Constants.MAX_SAFE_SMALL_INTEGER)`
      // (`common/config/editorOptions.ts:1286-1297`).
      expect(clampedStructuralDiffMaxComputationTime(null), 5000);
      expect(clampedStructuralDiffMaxComputationTime('nonsense'), 5000);
      expect(clampedStructuralDiffMaxComputationTime(true), 5000);
      expect(clampedStructuralDiffMaxComputationTime(1234), 1234);
      expect(clampedStructuralDiffMaxComputationTime(0), 0);
      expect(clampedStructuralDiffMaxComputationTime(-5), 0);
      expect(clampedStructuralDiffMaxComputationTime(12.9), 12);
      expect(clampedStructuralDiffMaxComputationTime('1500'), 1500);
      expect(clampedStructuralDiffMaxComputationTime('-5'), 0);
      expect(clampedStructuralDiffMaxComputationTime(1 << 30), 1 << 30);
      expect(clampedStructuralDiffMaxComputationTime((1 << 31) + 1), 1 << 30);
    });

    for (final String reason in <String>[
      'caller',
      'original changed',
      'modified changed',
      'original disposed',
      'modified disposed',
    ]) {
      test('cancels a pending provider when $reason', () async {
        final CancellationTokenSource source = CancellationTokenSource();
        final Completer<CancellationToken> started =
            Completer<CancellationToken>();
        final Completer<StructuralDiff?> pending = Completer<StructuralDiff?>();
        register((o, m, context, token) {
          started.complete(token);
          return pending.future;
        });

        final Future<void> rejected = expectLater(
          compute(token: source.token),
          throwsA(isA<CancellationError>()),
        );
        final CancellationToken providerToken = await started.future;
        switch (reason) {
          case 'caller':
            source.cancel();
          case 'original changed':
            originalDocument.setValue('changed');
          case 'modified changed':
            modifiedDocument.setValue('changed');
          case 'original disposed':
            disposeOriginalModel();
          case 'modified disposed':
            disposeModifiedModel();
        }
        await rejected;
        expect(providerToken.isCancelled, isTrue);
        pending.complete(null);
        await Future<void>.delayed(Duration.zero);
      });
    }

    test('cancels a pending provider when the modified model language changes '
        '(via the model change listener)', () async {
      // Document has no language-event API; the adapter's addChangeListener
      // hook is how a host forwards `ITextModel.onDidChangeLanguage`.
      final CancellationTokenSource source = CancellationTokenSource();
      final Completer<CancellationToken> started =
          Completer<CancellationToken>();
      final Completer<StructuralDiff?> pending = Completer<StructuralDiff?>();
      register((o, m, context, token) {
        started.complete(token);
        return pending.future;
      });
      final Future<void> rejected = expectLater(
        compute(token: source.token),
        throwsA(isA<CancellationError>()),
      );
      final CancellationToken providerToken = await started.future;
      fireModifiedModelChange();
      await rejected;
      expect(providerToken.isCancelled, isTrue);
      pending.complete(null);
      await Future<void>.delayed(Duration.zero);
    });

    test('concurrent computations keep independent contexts and '
        'cancellation', () async {
      final List<StructuralDiffContext> contexts = <StructuralDiffContext>[];
      final List<CancellationToken> tokens = <CancellationToken>[];
      final List<Completer<StructuralDiff?>> pending =
          <Completer<StructuralDiff?>>[
            Completer<StructuralDiff?>(),
            Completer<StructuralDiff?>(),
          ];
      final List<Completer<void>> started = <Completer<void>>[
        Completer<void>(),
        Completer<void>(),
      ];
      int call = 0;
      register((o, m, context, token) {
        final int index = call++;
        contexts.add(context);
        tokens.add(token);
        started[index].complete();
        return pending[index].future;
      });

      final CancellationTokenSource firstSource = CancellationTokenSource();
      final CancellationTokenSource secondSource = CancellationTokenSource();
      final Future<void> firstRejected = expectLater(
        compute(token: firstSource.token),
        throwsA(isA<CancellationError>()),
      );
      await started[0].future;
      final Future<StructuralDiffResult?> second = compute(
        token: secondSource.token,
      );
      await started[1].future;

      expect(identical(contexts[0], contexts[1]), isFalse);
      expect(identical(tokens[0], tokens[1]), isFalse);
      firstSource.cancel();
      await firstRejected;
      expect(tokens[0].isCancelled, isTrue);
      expect(tokens[1].isCancelled, isFalse);

      pending[1].complete(createResult(contexts[1]));
      pending[0].complete(null);
      final StructuralDiffResult? secondResult = await second;
      expect(secondResult, isNotNull);
      expect(identical(secondResult!.context, contexts[1]), isTrue);
      expect(tokens[1].isCancelled, isFalse);
    });

    test('rejects a provider result that resolves after the model was '
        'disposed without a cancellation event', () async {
      // A host may report disposal through `isDisposed` without firing the
      // model change listeners (a bare `Document` cannot fire them at all).
      // The pending provider is then not cancelled promptly, but its result
      // must still be rejected by `checkCancellation`.
      final Completer<StructuralDiff?> pending = Completer<StructuralDiff?>();
      final Completer<void> started = Completer<void>();
      register((o, m, context, token) {
        if (!started.isCompleted) started.complete();
        return pending.future;
      });
      final Future<StructuralDiffResult?> future = compute();
      await started.future;
      originalDisposed = true;
      originalDocument.dispose();
      pending.complete(createResult(StructuralDiffContext(changes: [])));
      await expectLater(future, throwsA(isA<CancellationError>()));
    });

    test('cancels while computing the text diff', () async {
      final Completer<DocumentDiff?> pending = Completer<DocumentDiff?>();
      final Completer<void> started = Completer<void>();
      textDiffInterceptor = (o, m, options, token) {
        if (!started.isCompleted) started.complete();
        return pending.future;
      };
      register(
        (o, m, context, _) =>
            throw StateError('Must not invoke a provider after cancellation'),
      );
      final Future<void> rejected = expectLater(
        compute(),
        throwsA(isA<CancellationError>()),
      );
      await started.future;
      originalDocument.setValue('changed');
      await rejected;
      pending.complete(null);
      await Future<void>.delayed(Duration.zero);
    });

    test(
      'does not invoke providers for an already cancelled request',
      () async {
        register(
          (o, m, context, _) =>
              throw StateError('Must not invoke a provider after cancellation'),
        );
        final CancellationTokenSource cancelledSource =
            CancellationTokenSource()..cancel();
        await expectLater(
          compute(token: cancelledSource.token),
          throwsA(isA<CancellationError>()),
        );
        expect(computations, 0);
      },
    );

    test('does not fall back after provider cancellation', () async {
      final List<Object> providerErrors = <Object>[];
      final List<String> wildcardCalls = <String>[];
      register((o, m, context, _) {
        wildcardCalls.add('wildcard');
        throw StateError('Must not try another provider after cancellation');
      });
      register(
        (o, m, context, _) => throw const CancellationError(),
        selector: const LanguageSelector.language('modified-language'),
        // See above: an explicit priority must exceed the selector score
        // (10) so the cancelling provider is the one asked first.
        priority: 99,
      );
      await expectLater(
        compute(onProviderError: providerErrors.add),
        throwsA(isA<CancellationError>()),
      );
      expect(providerErrors, isEmpty);
      expect(wildcardCalls, isEmpty);
    });

    test(
      'rejects an already disposed model before computing a text diff',
      () async {
        originalDisposed = true;
        register((o, m, context, _) => createResult(context));
        await expectLater(compute(), throwsA(isA<CancellationError>()));
        expect(computations, 0);
      },
    );

    test(
      'uses the existing DocumentDiffProvider as the text-diff service',
      () async {
        // Extra port-only integration case: `structuralDiffTextDiffComputer`
        // adapts the worker replacement (`DocumentDiffProvider`) so the actual
        // port diff algorithm feeds `StructuralDiffs.compute`.
        final Document originalDoc = Document.create('const value = 1;\n');
        final Document modifiedDoc = Document.create('const value = 2;\n');
        final StructuralDiffModel originalModel = StructuralDiffModel(
          id: 'sd-real-original:/file.ts',
          document: originalDoc,
          languageId: 'dart',
        );
        final StructuralDiffModel modifiedModel = StructuralDiffModel(
          id: 'sd-real-modified:/file.ts',
          document: modifiedDoc,
          languageId: 'dart',
        );
        final LanguageFeatureRegistry<StructuralDiffProvider> dartRegistry =
            LanguageFeatureRegistry<StructuralDiffProvider>();
        StructuralDiffContext? context;
        dartRegistry.register(
          selector: const LanguageSelector.language('dart'),
          provider: _FnProvider((o, m, value, _) {
            expect(identical(o, originalModel), isTrue);
            expect(identical(m, modifiedModel), isTrue);
            context = value;
            return StructuralDiff(
              root: StructuralDiffNode(
                id: 'file',
                originalItem: StructuralDiffItem(
                  name: 'file.ts',
                  kind: 'file',
                  range: originalDoc.getFullModelRange(),
                ),
                modifiedItem: StructuralDiffItem(
                  name: 'file.ts',
                  kind: 'file',
                  range: modifiedDoc.getFullModelRange(),
                ),
                originalChanges: <StructuralDiffCoverage>[
                  StructuralDiffCoverage(
                    textChangeIndex: 0,
                    range: value.changes.single.originalRange,
                    classification: StructuralDiffClassification.other,
                  ),
                ],
                modifiedChanges: <StructuralDiffCoverage>[
                  StructuralDiffCoverage(
                    textChangeIndex: 0,
                    range: value.changes.single.modifiedRange,
                    classification: StructuralDiffClassification.other,
                  ),
                ],
                children: const <StructuralDiffNode>[],
              ),
              isIncomplete: false,
            );
          }),
        );
        final StructuralDiffResult? result = await StructuralDiffs.compute(
          structuralDiffTextDiffComputer(DocumentDiffProvider()),
          6000,
          dartRegistry,
          originalModel,
          modifiedModel,
          CancellationTokenSource().token,
        );
        expect(result, isNotNull);
        expect(_contextShape(context!), <Object?>[
          <String, Object?>{
            'originalRange': <int>[1, 15, 1, 16],
            'modifiedRange': <int>[1, 15, 1, 16],
          },
        ]);
      },
    );

    test(
      'StructuralDiffService registers providers in registry order',
      () async {
        final StructuralDiffService service = StructuralDiffService();
        final List<String> calls = <String>[];
        final MonacoDisposable first = service.registerProvider(
          selector: wildcard,
          provider: _FnProvider((o, m, context, _) {
            calls.add('first');
            return null;
          }),
        );
        final MonacoDisposable second = service.registerProvider(
          selector: wildcard,
          provider: _FnProvider((o, m, context, _) {
            calls.add('second');
            return createResult(context);
          }),
        );
        final StructuralDiffResult? result = await service.compute(
          textDiffComputer,
          null,
          original,
          modified,
          neverCancelled,
        );
        expect(result, isNotNull);
        // Equal priorities: later registration first (upstream
        // LanguageFeatureRegistry._compareByScoreAndTime).
        expect(calls, <String>['second']);

        calls.clear();
        second();
        second(); // idempotent
        first(); // registry now empty
        expect(
          await service.compute(
            textDiffComputer,
            null,
            original,
            modified,
            neverCancelled,
          ),
          isNull,
        );
        expect(calls, isEmpty);
      },
    );
  });
}
