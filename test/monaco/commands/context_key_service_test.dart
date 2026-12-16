// The `when` expression subset used by keybindings.
import 'package:flutter_test/flutter_test.dart';
import 'package:semi_design_flutter/src/monaco/commands/context_key_service.dart';

void main() {
  late ContextKeyService keys;
  setUp(() {
    keys = ContextKeyService(<String, Object?>{
      'editorTextFocus': true,
      'editorReadOnly': false,
      'editorLangId': 'dart',
      'tabCount': 4,
    });
  });

  test('null and empty expressions are true', () {
    expect(keys.evaluate(null), isTrue);
    expect(keys.evaluate(''), isTrue);
    expect(keys.evaluate('   '), isTrue);
  });

  test('bare keys and negation', () {
    expect(keys.evaluate('editorTextFocus'), isTrue);
    expect(keys.evaluate('editorReadOnly'), isFalse);
    expect(keys.evaluate('!editorReadOnly'), isTrue);
    expect(keys.evaluate('!!editorTextFocus'), isTrue);
    expect(keys.evaluate('missingKey'), isFalse);
  });

  test('conjunction and disjunction', () {
    expect(keys.evaluate('editorTextFocus && !editorReadOnly'), isTrue);
    expect(keys.evaluate('editorTextFocus && editorReadOnly'), isFalse);
    expect(keys.evaluate('editorReadOnly || editorTextFocus'), isTrue);
    expect(keys.evaluate('editorTextFocus || editorReadOnly'), isTrue);
    expect(keys.evaluate('editorReadOnly || missingKey'), isFalse);
  });

  test('parentheses override precedence', () {
    expect(
      keys.evaluate('editorReadOnly || (editorTextFocus && !editorReadOnly)'),
      isTrue,
    );
    expect(
      keys.evaluate('(editorTextFocus || editorReadOnly) && editorReadOnly'),
      isFalse,
    );
    expect(keys.evaluate('!(editorTextFocus || editorReadOnly)'), isFalse);
  });

  test('comparisons use string, number and boolean values', () {
    expect(keys.evaluate("editorLangId == 'dart'"), isTrue);
    expect(keys.evaluate('editorLangId == "dart"'), isTrue);
    expect(keys.evaluate("editorLangId == 'json'"), isFalse);
    expect(keys.evaluate("editorLangId != 'json'"), isTrue);
    expect(keys.evaluate('tabCount == 4'), isTrue);
    expect(keys.evaluate('tabCount == 2'), isFalse);
    expect(keys.evaluate('editorTextFocus == true'), isTrue);
    expect(keys.evaluate("missingKey != 'dart'"), isTrue);
  });

  test('malformed expressions throw FormatException', () {
    expect(() => keys.evaluate('editorTextFocus &&'), throwsFormatException);
    expect(() => keys.evaluate('(editorTextFocus'), throwsFormatException);
  });

  test('set, setAll and remove update lookups', () {
    keys.set('findWidgetVisible', true);
    keys.remove('editorTextFocus');
    expect(keys.evaluate('findWidgetVisible && !editorTextFocus'), isTrue);
    keys.setAll(<String, Object?>{'a': 1, 'b': true});
    expect(keys.get('a'), 1);
    expect(keys.getBool('b'), isTrue);
    expect(keys.getString('editorLangId'), 'dart');
  });

  test('in / not in support context collections and literal lists', () {
    keys.set('supportedLangs', <String>['dart', 'javascript']);
    expect(keys.evaluate('editorLangId in supportedLangs'), isTrue);
    expect(keys.evaluate('editorLangId not in supportedLangs'), isFalse);
    expect(keys.evaluate("editorLangId in 'dart json'"), isTrue);
    expect(keys.evaluate("editorLangId in 'json yaml'"), isFalse);
    expect(keys.evaluate("editorLangId not in 'json yaml'"), isTrue);
  });

  test('=~ evaluates regex literals', () {
    expect(keys.evaluate('editorLangId =~ /^da/'), isTrue);
    expect(keys.evaluate('editorLangId =~ /^js/'), isFalse);
    expect(keys.evaluate('editorLangId =~ /DART/i'), isTrue);
    keys.set('filePath', '/tmp/Foo.dart');
    expect(keys.evaluate(r'filePath =~ /\.dart$/'), isTrue);
  });
}
