// Port of the reference-parsing half of vscode-textmate
// `src/grammar/grammarDependencies.ts` @faa1ee7b (v9.4.0).
//
// An `include` string has five possible shapes, and which one it is decides how a
// rule is resolved:
//
//   `$base`                     → Base           the root grammar's own top level
//   `$self`                     → Self           the current grammar's top level
//   `source.js`                 → TopLevel       another grammar's top level
//   `source.js#entity.name`     → TopLevelRepo   another grammar's repository entry
//   `#entity.name`              → Relative       this grammar's repository entry
//
// The dependency-scanning half of the TS file (`ScopeDependencyProcessor`) belongs
// to grammar *loading* and lives in `grammar.dart`, next to the registry that uses
// it.

/// 1:1: `IncludeReferenceKind`.
class IncludeReferenceKind {
  const IncludeReferenceKind._();

  static const int base = 0;
  static const int self = 1;
  static const int relativeReference = 2;
  static const int topLevelReference = 3;
  static const int topLevelRepositoryReference = 4;
}

/// 1:1: the five `IncludeReference` classes, collapsed into one tagged record.
///
/// In TS each kind is its own class so the switch can narrow on `kind`. Dart has no
/// sum types; one class with a `kind` int carries the same information and the
/// resolve switch reads the same way.
class IncludeReference {
  const IncludeReference.base()
      : kind = IncludeReferenceKind.base,
        scopeName = null,
        ruleName = null;

  const IncludeReference.self()
      : kind = IncludeReferenceKind.self,
        scopeName = null,
        ruleName = null;

  const IncludeReference.relative(this.ruleName)
      : kind = IncludeReferenceKind.relativeReference,
        scopeName = null;

  const IncludeReference.topLevel(this.scopeName)
      : kind = IncludeReferenceKind.topLevelReference,
        ruleName = null;

  const IncludeReference.topLevelRepository(this.scopeName, this.ruleName)
      : kind = IncludeReferenceKind.topLevelRepositoryReference;

  final int kind;

  /// Set for the two top-level kinds.
  final String? scopeName;

  /// Set for [IncludeReferenceKind.relativeReference] and
  /// [IncludeReferenceKind.topLevelRepositoryReference].
  final String? ruleName;

  @override
  String toString() => 'IncludeReference(kind: $kind, '
      'scope: $scopeName, rule: $ruleName)';
}

/// 1:1: `parseInclude`.
IncludeReference parseInclude(String include) {
  if (include == r'$base') return const IncludeReference.base();
  if (include == r'$self') return const IncludeReference.self();

  final int indexOfSharp = include.indexOf('#');
  if (indexOfSharp == -1) {
    return IncludeReference.topLevel(include);
  } else if (indexOfSharp == 0) {
    return IncludeReference.relative(include.substring(1));
  } else {
    return IncludeReference.topLevelRepository(
      include.substring(0, indexOfSharp),
      include.substring(indexOfSharp + 1),
    );
  }
}

/// 1:1: `TopLevelRuleReference.toKey`.
String topLevelRuleReferenceKey(String scopeName) => scopeName;

/// 1:1: `TopLevelRepositoryRuleReference.toKey`.
String topLevelRepositoryRuleReferenceKey(String scopeName, String ruleName) =>
    '$scopeName#$ruleName';
