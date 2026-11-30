// dart_decls.dart — AST-based declaration extractor for the TS→Dart port
// comparison tool (`port_compare.cjs`). Reads absolute Dart file paths as JSON
// lines on stdin, prints a JSON map path -> declarations.
//
// Uses the `analyzer` package bundled with flutter_tools, e.g.:
//   dart --packages=$FLUTTER/packages/flutter_tools/.dart_tool/package_config.json \
//        tool/ts2dart/dart_decls.dart < files.json
import 'dart:convert';
import 'dart:io';

import 'package:analyzer/dart/analysis/utilities.dart';
import 'package:analyzer/dart/ast/ast.dart';

/// Literal text for a const initializer, or null when not a primitive literal.
String? literalText(Expression? node) {
  if (node == null) return null;
  if (node is IntegerLiteral) {
    final int? v = node.value;
    return v?.toString();
  }
  if (node is DoubleLiteral) return node.value?.toString();
  if (node is SimpleStringLiteral) return node.value;
  if (node is BooleanLiteral) return node.value.toString();
  if (node is NullLiteral) return 'null';
  if (node is PrefixExpression &&
      (node.operator.lexeme == '-' || node.operator.lexeme == '+')) {
    final String? inner = literalText(node.operand);
    if (inner == null || !RegExp(r'^-?\d+(\.\d+)?$').hasMatch(inner))
      return null;
    return node.operator.lexeme == '-'
        ? (-num.parse(inner.trim())).toString()
        : inner;
  }
  return null;
}

Map<String, Object?> paramInfo(FormalParameterList? list) {
  if (list == null) return <String, Object?>{'total': 0, 'required': 0};
  int total = 0;
  int required = 0;
  for (final FormalParameter p in list.parameters) {
    total++;
    final bool optional = p.isOptional || p.isNamed;
    final bool hasDefault =
        p is DefaultFormalParameter && p.defaultValue != null;
    if (!optional && !hasDefault) required++;
  }
  return <String, Object?>{'total': total, 'required': required};
}

void addField(
  FieldDeclaration f,
  Map<String, Object?> members,
  Map<String, Object?> consts,
  String prefix,
) {
  final bool isStatic = f.isStatic;
  for (final VariableDeclaration v in f.fields.variables) {
    final String name = v.name.lexeme;
    members[name] = <String, Object?>{'kind': isStatic ? 'field' : 'field'};
    final String? lit = literalText(v.initializer);
    if (lit != null && isStatic) consts['$prefix.$name'] = lit;
  }
}

Map<String, Object?> extract(String path) {
  final result = parseString(
    content: File(path).readAsStringSync(),
    path: path,
    throwIfDiagnostics: false,
  );
  final Map<String, Object?> classes = <String, Object?>{};
  final Map<String, Object?> enums = <String, Object?>{};
  final Map<String, Object?> functions = <String, Object?>{};
  final List<String> typedefs = <String>[];
  final Map<String, Object?> consts = <String, Object?>{};

  void addClassLike(String name, List<ClassMember> members) {
    final Map<String, Object?> ms = <String, Object?>{};
    for (final ClassMember m in members) {
      if (m is FieldDeclaration) {
        addField(m, ms, consts, name);
      } else if (m is MethodDeclaration) {
        final String kind = m.isGetter
            ? 'getter'
            : (m.isSetter ? 'setter' : 'method');
        final Map<String, Object?> info = <String, Object?>{'kind': kind};
        if (kind == 'method') info.addAll(paramInfo(m.parameters));
        ms[m.name.lexeme] = info;
      } else if (m is ConstructorDeclaration) {
        ms['constructor'] = <String, Object?>{'kind': 'constructor'}
          ..addAll(paramInfo(m.parameters));
        for (final FormalParameter p in m.parameters.parameters) {
          FormalParameter base = p;
          if (base is DefaultFormalParameter) base = base.parameter;
          if (base is FieldFormalParameter && base.name != null) {
            ms[base.name!.lexeme] = <String, Object?>{'kind': 'property'};
          }
        }
      }
    }
    classes[name] = <String, Object?>{'kind': 'class', 'members': ms};
  }

  for (final CompilationUnitMember d in result.unit.declarations) {
    if (d is ClassDeclaration) {
      addClassLike(d.name.lexeme, d.members);
    } else if (d is MixinDeclaration) {
      addClassLike(d.name.lexeme, d.members);
    } else if (d is EnumDeclaration) {
      final Map<String, Object?> ms = <String, Object?>{};
      for (final EnumConstantDeclaration c in d.constants) {
        ms[c.name.lexeme] = <String, Object?>{'kind': 'enum-member'};
      }
      for (final ClassMember m in d.members) {
        if (m is MethodDeclaration) {
          ms[m.name.lexeme] = <String, Object?>{
            'kind': m.isGetter ? 'getter' : 'method',
          };
        } else if (m is FieldDeclaration) {
          addField(m, ms, consts, d.name.lexeme);
        }
      }
      enums[d.name.lexeme] = ms;
      classes[d.name.lexeme] = <String, Object?>{
        'kind': 'class',
        'members': ms,
      };
    } else if (d is FunctionDeclaration) {
      final Map<String, Object?> info = <String, Object?>{
        'kind': 'function',
        'arity': true,
      };
      info.addAll(paramInfo(d.functionExpression.parameters));
      functions[d.name.lexeme] = info;
    } else if (d is TopLevelVariableDeclaration) {
      for (final VariableDeclaration v in d.variables.variables) {
        final String name = v.name.lexeme;
        if (!functions.containsKey(name)) {
          functions[name] = <String, Object?>{'kind': 'variable'};
        }
        final String? lit = literalText(v.initializer);
        if (lit != null) consts[name] = lit;
      }
    } else if (d is GenericTypeAlias ||
        d is FunctionTypeAlias ||
        d is ClassTypeAlias) {
      // ignore: avoid_dynamic_calls
      final dynamic named = d;
      final String? name = named.name?.lexeme;
      if (name != null) typedefs.add(name);
    }
  }

  return <String, Object?>{
    'classes': classes,
    'enums': enums,
    'functions': functions,
    'typedefs': typedefs,
    'consts': consts,
  };
}

void main() {
  final List<String> paths = <String>[];
  while (true) {
    final String? line = stdin.readLineSync(encoding: utf8);
    if (line == null) break;
    if (line.trim().isNotEmpty) paths.add(line.trim());
  }
  final Map<String, Object?> out = <String, Object?>{};
  for (final String p in paths) {
    try {
      out[p] = extract(p);
    } catch (e) {
      out[p] = <String, Object?>{'error': '$e'};
    }
  }
  stdout.write(jsonEncode(out));
}
