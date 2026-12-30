// Candidate-scored provider walk for `SelectionRangeService` — MON-F-52
// residual (the language-feature services still on the language-id-only
// registry arm).
//
// Upstream evidence (VS Code `src/vs/editor/`, bfbf12b35b9):
//
//  * `contrib/smartSelect/browser/smartSelect.ts:212-215`
//        const providers = registry.all(model)
//            .concat(new WordSelectionRangeProvider(options.selectSubwords));
//        if (providers.length === 1) {
//            providers.unshift(new BracketSelectionRangeProvider());
//        }
//    `all(model)` — not `ordered(model)` — is the walk smart select uses, and
//    the word provider is ALWAYS appended, so `providers.length === 1` means
//    exactly "no language provider matched".
//  * `common/languageFeatureRegistry.ts:104-120` — `all(model)` runs
//    `_updateScores(model, false)` (`:109`) and then pushes every `_entries`
//    element with `_score > 0`, in `_entries` order.
//  * `common/languageFeatureRegistry.ts:171-207` — `_updateScores` scores each
//    selector against the model (`:189`, incl. scheme/pattern/glob and the
//    `shouldSynchronizeModel` sync gate) and *then*
//    `this._entries.sort(LanguageFeatureRegistry._compareByScoreAndTime)`
//    (`:206-207`) — an in-place sort of `_entries`. `all()` therefore returns
//    `_compareByScoreAndTime` order (`:210-232`): score descending, non-builtin
//    before builtin, later registration first. Because `all` hardcodes
//    `recursive = false` (`:109`) and `ordered` defaults it to `false`
//    (`:134`, `_orderedForEach` `:158-167`), `all(model)` and `ordered(model)`
//    produce the same result on this path — the port mirrors both with the one
//    candidate walk `LanguageFeatureRegistry.providersForCandidate`
//    (`language_features.dart:1120-1141`), which sorts with the port's
//    `_compareByScoreAndTime` counterpart.
//  * `common/languageSelector.ts:45-60,66-68,78-126` — string/filter scoring:
//    10 for an exact language/scheme/pattern match, 5 for `'*'`, 0 otherwise,
//    and 0 for everything (except `hasAccessToAllModels`) on an
//    unsynchronized (> 50 MB) model.
//
// The legacy `providersFor(languageId)` arm only consults
// `LanguageSelector.matches(id)` (`language_features.dart:424-431`), which
// cannot see `scheme`, `globPattern` or the synchronization gate, so every
// test below pins the behaviour that arm gets wrong.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/controller/monaco_editor_controller.dart';
import 'package:semi_design_flutter/src/monaco/language/language_features.dart';
import 'package:semi_design_flutter/src/monaco/language/selection_range.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/document.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/position.dart';
import 'package:semi_design_flutter/src/monaco/textbuffer/range.dart';

const String _documentUri = 'file:///work/main.dart';
const String _untitledUri = 'untitled:Untitled-1';

/// `("bar")` of the fixture `foo("bar")` — the range only the built-in
/// `BracketSelectionRangeProvider` contributes (captured from the port's
/// bracket provider; the word provider never produces a paren-inclusive
/// range). Its presence is how these tests observe the upstream
/// `providers.length === 1` gate (`smartSelect.ts:217-220`).
final Range _bracketRange = Range(1, 4, 1, 11);

class _Provider implements SelectionRangeProvider {
  _Provider(this.name, {this.order, this.throwError = false});

  final String name;
  final List<String>? order;
  final bool throwError;
  int calls = 0;

  @override
  Future<List<List<SelectionRange>>?> provideSelectionRanges(
    Document model,
    List<Position> positions,
    CancellationToken token,
  ) async {
    calls++;
    order?.add(name);
    if (throwError) throw StateError('selection range failed');
    final List<Range> ranges = <Range>[Range(1, 5, 1, 10)];
    final List<List<SelectionRange>> output = <List<SelectionRange>>[];
    for (int i = 0; i < positions.length; i++) {
      output.add(<SelectionRange>[
        for (final Range range in ranges) SelectionRange(range: range),
      ]);
    }
    return output;
  }
}

MonacoEditorController _controller({
  String languageId = 'dart',
  String? documentUri = _documentUri,
  String text = 'foo("bar")\nbaz',
}) => MonacoEditorController(
  text: text,
  languageId: languageId,
  documentUri: documentUri,
);

Future<List<Range>> _chain(
  SelectionRangeService service,
  MonacoEditorController controller,
) async {
  final List<List<Range>> chains = await service.provideSelectionRanges(
    controller: controller,
    positions: const <Position>[Position(1, 6)],
  );
  return chains.single;
}

void main() {
  group('smartSelect.ts:212 — registry.all(model) selects on the candidate', () {
    test('(a) a scheme-only registration the language-id arm misses is reached',
        () async {
      // `{ scheme: 'file' }` has no `language`, so `matches('dart')` is false
      // (`language_features.dart:429-430`) while `score(...)` is 10 for a
      // `file:` URI (`languageSelector.ts:78-86`).
      final SelectionRangeService service = SelectionRangeService();
      final _Provider scheme = _Provider('scheme');
      service.registry.register(
        selector: const LanguageSelector.filter(scheme: 'file'),
        provider: scheme,
      );
      final MonacoEditorController controller = _controller();
      final List<Range> chain = await _chain(service, controller);
      expect(scheme.calls, 1, reason: 'all(model) scores `scheme:"file"` 10');
      expect(chain, contains(Range(1, 5, 1, 10)));
      controller.dispose();
    });

    test('(a) a glob-only registration the language-id arm misses is reached',
        () async {
      // A `pattern`/`globPattern` filter without a `language` never matches a
      // language id (`languageSelector.ts:121` matches `candidateUri.fsPath`)
      // but scores 10 when the document path matches the glob.
      final SelectionRangeService service = SelectionRangeService();
      final _Provider glob = _Provider('glob');
      service.registry.register(
        selector: const LanguageSelector.globPattern('**/*.dart'),
        provider: glob,
      );
      final MonacoEditorController controller = _controller();
      final List<Range> chain = await _chain(service, controller);
      expect(glob.calls, 1, reason: 'all(model) scores the matching glob 10');
      expect(chain, contains(Range(1, 5, 1, 10)));
      controller.dispose();
    });

    test('(a) converse: language matches but the scheme excludes → not reached',
        () async {
      // `matches('dart')` is true (the language arm only), but
      // `score(...)` returns 0 on the `untitled:` URI
      // (`languageSelector.ts:82-85`), so `all(model)` drops it.
      final SelectionRangeService service = SelectionRangeService();
      final _Provider scheme = _Provider('scheme');
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'dart',
          scheme: 'file',
        ),
        provider: scheme,
      );
      final MonacoEditorController controller = _controller(
        documentUri: _untitledUri,
      );
      final List<Range> chain = await _chain(service, controller);
      expect(scheme.calls, 0, reason: 'score 0 → not in all(model)');
      // With no language provider left the upstream gate (`smartSelect.ts:217`)
      // sees only the word provider and prepends the bracket provider.
      expect(chain, contains(_bracketRange));
      controller.dispose();
    });

    test('(a) converse: language matches but the glob excludes → not reached',
        () async {
      final SelectionRangeService service = SelectionRangeService();
      final _Provider glob = _Provider('glob');
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'dart',
          globPattern: '**/*.js',
        ),
        provider: glob,
      );
      final MonacoEditorController controller = _controller();
      final List<Range> chain = await _chain(service, controller);
      expect(glob.calls, 0, reason: 'languageSelector.ts:124 zeroes the filter');
      expect(chain, contains(_bracketRange));
      controller.dispose();
    });

    test('(b) the 50 MB sync gate drops ordinary registrations', () async {
      final _Provider ordinary = _Provider('ordinary');
      final _Provider allModels = _Provider('all-models');
      final SelectionRangeService service = SelectionRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: ordinary,
      );
      service.registry.register(
        selector: const LanguageSelector.language(
          'dart',
          hasAccessToAllModels: true,
        ),
        provider: allModels,
      );
      final Document tooLarge = Document.create('a' * (kModelSyncLimit + 1));
      final MonacoEditorController big = MonacoEditorController(
        model: tooLarge,
        languageId: 'dart',
        documentUri: _documentUri,
      );
      await service.provideSelectionRanges(
        controller: big,
        positions: const <Position>[Position(1, 1)],
      );
      expect(
        ordinary.calls,
        0,
        reason: 'languageSelector.ts:66-68: score 0 without synchronization',
      );
      expect(allModels.calls, 1, reason: 'hasAccessToAllModels escapes the gate');
      big.dispose();
      tooLarge.dispose();

      // Control: the same registry on a small model still asks the ordinary
      // provider, so the drop above is the size gate alone.
      final Document small = Document.create('ab');
      final MonacoEditorController normal = MonacoEditorController(
        model: small,
        languageId: 'dart',
        documentUri: _documentUri,
      );
      await service.provideSelectionRanges(
        controller: normal,
        positions: const <Position>[Position(1, 1)],
      );
      expect(ordinary.calls, 1, reason: 'control: small model is synchronized');
      normal.dispose();
      small.dispose();
    });

    test('(c) a plain language-id registration still works (regression)',
        () async {
      final SelectionRangeService service = SelectionRangeService();
      final _Provider plain = _Provider('plain');
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: plain,
      );
      // With a document URI …
      final MonacoEditorController withUri = _controller();
      expect(await _chain(service, withUri), isNot(contains(_bracketRange)));
      expect(plain.calls, 1);
      withUri.dispose();
      // … and without one (the candidate carries no URI, so only
      // language/notebook-only selectors can still match).
      final MonacoEditorController withoutUri = _controller(documentUri: null);
      expect(await _chain(service, withoutUri), isNot(contains(_bracketRange)));
      expect(plain.calls, 2);
      withoutUri.dispose();
    });

    test('(d) provider order is the upstream score order, not registration '
        'order (languageFeatureRegistry.ts:206-207,210-232)', () async {
      final List<String> order = <String>[];
      final SelectionRangeService service = SelectionRangeService();
      // Registered in the opposite order to their scores: `language:'dart'`
      // scores 10, `language:'*'` scores 5 (`languageSelector.ts:54-57,91-92`),
      // so `all(model)` must still ask `high` first.
      final _Provider high = _Provider('high', order: order);
      final _Provider low = _Provider('low', order: order);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: high,
      );
      service.registry.register(
        selector: const LanguageSelector.language('*'),
        provider: low,
      );
      final MonacoEditorController controller = _controller();
      await _chain(service, controller);
      expect(
        order,
        <String>['high', 'low'],
        reason: '_compareByScoreAndTime sorts score 10 before score 5',
      );
      expect(high.calls, 1);
      expect(low.calls, 1);
      controller.dispose();
    });

    test('(d) equal scores keep the later registration first', () async {
      final List<String> order = <String>[];
      final SelectionRangeService service = SelectionRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('first', order: order),
      );
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('second', order: order),
      );
      final MonacoEditorController controller = _controller();
      await _chain(service, controller);
      expect(
        order,
        <String>['second', 'first'],
        reason: '`_time` descending on equal scores '
            '(languageFeatureRegistry.ts:226-231)',
      );
      controller.dispose();
    });

    test('(e) the bracket fallback fires exactly when upstream does',
        () async {
      // `providers = all(model).concat(word)`; `providers.length === 1`
      // (smartSelect.ts:217) only when `all(model)` returned nothing.
      final SelectionRangeService none = SelectionRangeService();
      none.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: _Provider('json'),
      );
      final MonacoEditorController c1 = _controller();
      expect(
        await _chain(none, c1),
        contains(_bracketRange),
        reason: 'no matching language provider → bracket + word',
      );
      c1.dispose();

      final SelectionRangeService one = SelectionRangeService();
      one.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('dart'),
      );
      final MonacoEditorController c2 = _controller();
      expect(
        await _chain(one, c2),
        isNot(contains(_bracketRange)),
        reason: 'one language provider + word = length 2 → no bracket',
      );
      c2.dispose();

      final SelectionRangeService two = SelectionRangeService();
      two.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('a'),
      );
      two.registry.register(
        selector: const LanguageSelector.language('*'),
        provider: _Provider('b'),
      );
      final MonacoEditorController c3 = _controller();
      expect(
        await _chain(two, c3),
        isNot(contains(_bracketRange)),
        reason: 'two language providers + word = length 3 → no bracket',
      );
      c3.dispose();
    });

    test('(f) a throwing provider is isolated (onUnexpectedExternalError)',
        () async {
      final List<String> order = <String>[];
      final SelectionRangeService service = SelectionRangeService();
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: _Provider('boom', order: order, throwError: true),
      );
      final _Provider good = _Provider('good', order: order);
      service.registry.register(
        selector: const LanguageSelector.language('dart'),
        provider: good,
      );
      final MonacoEditorController controller = _controller();
      final List<Range> chain = await _chain(service, controller);
      expect(order, <String>['good', 'boom']);
      expect(chain, contains(Range(1, 5, 1, 10)));
      controller.dispose();

      // A throwing provider alone must leave the built-in word provider
      // intact: the service returns a chain instead of propagating the error.
      final SelectionRangeService alone = SelectionRangeService();
      alone.registry.register(
        selector: const LanguageSelector.filter(scheme: 'file'),
        provider: _Provider('boom', throwError: true),
      );
      final MonacoEditorController c2 = _controller();
      final List<Range> fallback = await _chain(alone, c2);
      expect(fallback, isNotEmpty, reason: 'the word provider still answers');
      expect(
        fallback,
        isNot(contains(_bracketRange)),
        reason: 'the (matching) language provider keeps the length at 2',
      );
      c2.dispose();
    });

    test('(g) the legacy providersFor(languageId) arm is unchanged', () async {
      final SelectionRangeService service = SelectionRangeService();
      final _Provider scheme = _Provider('scheme');
      service.registry.register(
        selector: const LanguageSelector.filter(
          language: 'dart',
          scheme: 'file',
        ),
        provider: scheme,
      );
      final _Provider other = _Provider('other');
      service.registry.register(
        selector: const LanguageSelector.language('json'),
        provider: other,
      );
      // Language-id-only: the scheme constraint is invisible here, exactly as
      // before this gap was closed.
      final List<SelectionRangeProvider> dartProviders = service.registry
          .providersFor('dart');
      expect(dartProviders, hasLength(1));
      expect(dartProviders.single, same(scheme));
      final List<SelectionRangeProvider> jsonProviders = service.registry
          .providersFor('json');
      expect(jsonProviders, hasLength(1));
      expect(jsonProviders.single, same(other));
      expect(service.registry.providersFor('go'), isEmpty);

      // … while the service itself no longer uses that arm.
      final MonacoEditorController controller = _controller(
        documentUri: _untitledUri,
      );
      await _chain(service, controller);
      expect(scheme.calls, 0, reason: 'the service scores the candidate');
      controller.dispose();
    });
  });
}
