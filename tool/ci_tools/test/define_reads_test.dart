import 'package:ci_tools/defines.dart';
import 'package:test/test.dart';

void main() {
  List<DefineRead> reads(String source) =>
      findDefineReads(source, path: 'lib/config.dart');

  DefineFile file(String path, String json) =>
      parseDefineFile(json, path: path);

  group('findDefineReads', () {
    test('finds the three fromEnvironment calls and hasEnvironment', () {
      final found = reads('''
const url = String.fromEnvironment('API_URL');
const retries = int.fromEnvironment("RETRIES", defaultValue: 3);
const analytics = bool.fromEnvironment('ANALYTICS');
const hasDsn = bool.hasEnvironment('SENTRY_DSN');
''');

      expect(found.map((r) => r.key), [
        'API_URL',
        'RETRIES',
        'ANALYTICS',
        'SENTRY_DSN',
      ]);
      expect(found.map((r) => r.type), [
        DefineType.text,
        DefineType.number,
        DefineType.boolean,
        null,
      ]);
      expect(found.map((r) => r.line), [1, 2, 3, 4]);
      expect(found.map((r) => r.call), [
        'String.fromEnvironment',
        'int.fromEnvironment',
        'bool.fromEnvironment',
        'bool.hasEnvironment',
      ]);
      expect(found.first.where, 'lib/config.dart:1');
    });

    test('a call over several lines has the line where it starts', () {
      final found = reads('''
class Config {
  static const title = String.fromEnvironment(
    'APP_TITLE',
    defaultValue: 'Example',
  );
}
''');

      expect(found.single.key, 'APP_TITLE');
      expect(found.single.line, 2);
    });

    test('const, a prefix-free receiver and a raw string are read', () {
      final found = reads(
        "final a = const String.fromEnvironment(r'A'); "
        "final b = const bool . fromEnvironment ( 'B' );",
      );

      expect(found.map((r) => r.key), ['A', 'B']);
    });

    test('comments are not searched', () {
      final found = reads('''
/// Read with String.fromEnvironment('DOC').
// const old = int.fromEnvironment('LINE');
/* bool.fromEnvironment('BLOCK') /* nested */ bool.hasEnvironment('STILL') */
const real = String.fromEnvironment('REAL'); // int.fromEnvironment('TAIL')
''');

      expect(found.map((r) => r.key), ['REAL']);
      expect(found.single.line, 4);
    });

    test('the text of a string is not searched', () {
      final found = reads('''
const help = "Set it with String.fromEnvironment('IN_TEXT')";
const raw = r'int.fromEnvironment("IN_RAW") \$';
const long = \'\'\'
bool.fromEnvironment('IN_LONG')
\'\'\';
const escaped = 'it\\'s int.fromEnvironment("AFTER_ESCAPE")';
const real = int.fromEnvironment('REAL');
''');

      expect(found.map((r) => r.key), ['REAL']);
      expect(found.single.line, 7);
    });

    test('code inside an interpolation is searched', () {
      final found = reads(
        "final label = 'v\${const String.fromEnvironment('VERSION')} "
        "(\${{'a': 1}['a']})'; const b = bool.fromEnvironment('AFTER');",
      );

      expect(found.map((r) => r.key), ['VERSION', 'AFTER']);
    });

    test('a comment sign inside a string does not hide the code after it', () {
      final found = reads('''
const url = 'https://example.com'; const a = String.fromEnvironment('A');
const b = '/* not a comment'; const c = String.fromEnvironment('C');
''');

      expect(found.map((r) => r.key), ['A', 'C']);
    });

    test('a key that is not one plain text has no name', () {
      final found = reads(r'''
String read(String name) => String.fromEnvironment(name);
const a = String.fromEnvironment('PRE' 'FIX');
const b = String.fromEnvironment('PRE_$suffix');
const c = String.fromEnvironment('A' + 'B');
const d = String.fromEnvironment('');
const e = String.fromEnvironment("""LONG""");
const f = String.fromEnvironment('A\tB');
''');

      expect(found, hasLength(7));
      expect(found.map((r) => r.key), everyElement(isNull));
      expect(found.map((r) => r.line), [1, 2, 3, 4, 5, 6, 7]);
    });

    test('other things called fromEnvironment are left alone', () {
      final found = reads('''
final a = Config.fromEnvironment('A');
final b = MyString.fromEnvironment('B');
final c = config.String.fromEnvironment('C');
final d = int.hasEnvironment('D');
final e = String.hasEnvironment('E');
final f = fromEnvironment('F');
''');

      expect(found, isEmpty);
    });

    test('an unfinished file does not throw', () {
      expect(reads("const a = String.fromEnvironment('A"), hasLength(1));
      expect(reads('const a = String.fromEnvironment('), hasLength(1));
      expect(reads("/* open comment String.fromEnvironment('A')"), isEmpty);
      expect(reads("const a = 'open String.fromEnvironment(\"A\")"), isEmpty);
      expect(reads(''), isEmpty);
    });
  });

  group('DefineFile.canBeReadAs', () {
    final dev = file(
      'dev.json',
      '{"TEXT": "abc", "N": 3, "B": true, "QUOTED_N": "30", '
          '"QUOTED_B": "false", "UPPER": "TRUE", "SPACED": " 3 ", "EMPTY": ""}',
    );

    test('everything can be read as text', () {
      for (final key in dev.types.keys) {
        expect(dev.canBeReadAs(key, DefineType.text), isTrue, reason: key);
      }
    });

    test('a value is read as its own kind', () {
      expect(dev.canBeReadAs('N', DefineType.number), isTrue);
      expect(dev.canBeReadAs('B', DefineType.boolean), isTrue);
      expect(dev.canBeReadAs('N', DefineType.boolean), isFalse);
      expect(dev.canBeReadAs('B', DefineType.number), isFalse);
    });

    test('text in quotes is read as a number or true/false when it is one', () {
      expect(dev.canBeReadAs('QUOTED_N', DefineType.number), isTrue);
      expect(dev.canBeReadAs('QUOTED_N', DefineType.boolean), isFalse);
      expect(dev.canBeReadAs('QUOTED_B', DefineType.boolean), isTrue);
      expect(dev.canBeReadAs('QUOTED_B', DefineType.number), isFalse);
      expect(dev.canBeReadAs('TEXT', DefineType.number), isFalse);
      expect(dev.canBeReadAs('TEXT', DefineType.boolean), isFalse);
      expect(dev.canBeReadAs('UPPER', DefineType.boolean), isFalse);
      expect(dev.canBeReadAs('EMPTY', DefineType.number), isFalse);
    });

    test('a key the file does not have cannot be read', () {
      expect(dev.canBeReadAs('NOPE', DefineType.text), isFalse);
    });

    test('the kind in the table stays text', () {
      expect(dev.types['QUOTED_N'], DefineType.text);
      expect(dev.types['QUOTED_B'], DefineType.text);
    });
  });

  group('checkDefineReads', () {
    final dev = file(
      'dev.json',
      '{"API_URL": "http://localhost", "RETRIES": 3, "ANALYTICS": false}',
    );
    final prod = file(
      'prod.json',
      '{"API_URL": "https://example.com", "RETRIES": 5, "ANALYTICS": true}',
    );

    test('passes when every key that is asked for is in the files', () {
      final result = checkDefineReads(
        [dev, prod],
        reads('''
const a = String.fromEnvironment('API_URL');
const b = int.fromEnvironment('RETRIES');
const c = bool.fromEnvironment('ANALYTICS');
const d = bool.hasEnvironment('API_URL');
'''),
      );

      expect(result.passed, isTrue);
      expect(result.problems, isEmpty);
      expect(result.unread, isEmpty);
      expect(result.toMarkdown(), contains('Passed: 3 keys in 4 calls.'));
    });

    test('a key that no file has is a problem, reported once', () {
      final result = checkDefineReads(
        [dev, prod],
        reads('''
const a = String.fromEnvironment('SENTRY_DSN');
const b = String.fromEnvironment('SENTRY_DSN');
'''),
      );

      expect(result.problems, [
        '"SENTRY_DSN" is read in lib/config.dart:1 with '
            'String.fromEnvironment and is in no define file. '
            'The app would always use its default value.',
      ]);
    });

    test('hasEnvironment of a key that no file has would always be false', () {
      final result = checkDefineReads([
        dev,
      ], reads("const a = bool.hasEnvironment('SENTRY_DSN');"));

      expect(result.problems.single, endsWith('It would always be false.'));
    });

    test('an optional key may be in no file', () {
      final found = reads("const a = bool.fromEnvironment('DEBUG_MENU');");

      expect(checkDefineReads([dev, prod], found).passed, isFalse);
      expect(
        checkDefineReads([dev, prod], found, optional: {'DEBUG_MENU'}).passed,
        isTrue,
      );
    });

    test('a key that only one file has is left to the comparison of the '
        'files', () {
      final onlyDev = file('dev.json', '{"DEBUG_MENU": true}');
      final empty = file('prod.json', '{}');

      final result = checkDefineReads([
        onlyDev,
        empty,
      ], reads("const a = bool.fromEnvironment('DEBUG_MENU');"));

      expect(result.passed, isTrue);
    });

    test('a number read as true/false and true/false read as a number', () {
      final result = checkDefineReads(
        [dev, prod],
        reads('''
const a = bool.fromEnvironment('RETRIES');
const b = int.fromEnvironment('ANALYTICS');
'''),
      );

      expect(result.problems, [
        '"RETRIES" is read in lib/config.dart:1 with bool.fromEnvironment, '
            'but its value in dev.json is a number. '
            'The app would use its default value there.',
        '"RETRIES" is read in lib/config.dart:1 with bool.fromEnvironment, '
            'but its value in prod.json is a number. '
            'The app would use its default value there.',
        '"ANALYTICS" is read in lib/config.dart:2 with int.fromEnvironment, '
            'but its value in dev.json is true/false. '
            'The app would use its default value there.',
        '"ANALYTICS" is read in lib/config.dart:2 with int.fromEnvironment, '
            'but its value in prod.json is true/false. '
            'The app would use its default value there.',
      ]);
    });

    test('text read as a number is a problem only where it is not one', () {
      final a = file('dev.json', '{"TIMEOUT": "30", "FLAG": "true"}');
      final b = file('prod.json', '{"TIMEOUT": "30s", "FLAG": "yes"}');

      final result = checkDefineReads(
        [a, b],
        reads('''
const t = int.fromEnvironment('TIMEOUT');
const f = bool.fromEnvironment('FLAG');
'''),
      );

      expect(result.problems, [
        '"TIMEOUT" is read in lib/config.dart:1 with int.fromEnvironment, '
            'but its value in prod.json is text that is not a whole number. '
            'The app would use its default value there.',
        '"FLAG" is read in lib/config.dart:2 with bool.fromEnvironment, '
            'but its value in prod.json is text that is not true or false. '
            'The app would use its default value there.',
      ]);
    });

    test('reading a number or true/false as text is fine', () {
      final result = checkDefineReads(
        [dev, prod],
        reads('''
const a = String.fromEnvironment('RETRIES');
const b = String.fromEnvironment('ANALYTICS');
'''),
      );

      expect(result.passed, isTrue);
    });

    test('the same mismatch in two places is reported once per file', () {
      final result = checkDefineReads(
        [dev],
        reads('''
const a = bool.fromEnvironment('RETRIES');
const b = bool.fromEnvironment('RETRIES');
'''),
      );

      expect(result.problems, hasLength(1));
    });

    test('a key that is broken in a file is not reported again', () {
      final broken = file('dev.json', '{"HOSTS": ["a"]}');

      final result = checkDefineReads([
        broken,
      ], reads("const a = String.fromEnvironment('HOSTS');"));

      expect(broken.problems, hasLength(1));
      expect(result.passed, isTrue);
    });

    test('keys nobody asks for are listed and are not a problem', () {
      final result = checkDefineReads([
        dev,
        prod,
      ], reads("const a = String.fromEnvironment('API_URL');"));

      expect(result.passed, isTrue);
      expect(result.unread, ['ANALYTICS', 'RETRIES']);
      expect(
        result.toMarkdown(),
        contains(
          'In the files and not asked for by the code that was searched: '
          '`ANALYTICS`, `RETRIES`.',
        ),
      );
    });

    test('a call without a plain key is listed and is not a problem', () {
      final result = checkDefineReads([
        dev,
      ], reads('String read(String n) => String.fromEnvironment(n);'));

      expect(result.passed, isTrue);
      expect(result.unnamed, hasLength(1));
      expect(
        result.toMarkdown(),
        contains(
          'Not checked, because the key is not one plain text: '
          '`lib/config.dart:1`.',
        ),
      );
    });

    test('the report has one row per key with every place', () {
      final result = checkDefineReads(
        [dev],
        [
          ...findDefineReads(
            "const a = String.fromEnvironment('API_URL');",
            path: 'lib/a.dart',
          ),
          ...findDefineReads(
            "\nconst b = bool.hasEnvironment('API_URL');",
            path: 'lib/b.dart',
          ),
        ],
      );

      expect(result.toMarkdown(), '''
### Defines the code asks for

Passed: 1 key in 2 calls.

| Key | Read with | Where |
| --- | --- | --- |
| `API_URL` | `String.fromEnvironment`, `bool.hasEnvironment` | `lib/a.dart:1`, `lib/b.dart:2` |

In the files and not asked for by the code that was searched: `ANALYTICS`, `RETRIES`.
''');
    });

    test('the report of a failure starts with the problems', () {
      final markdown = checkDefineReads([
        dev,
      ], reads("const a = String.fromEnvironment('NOPE');")).toMarkdown();

      expect(
        markdown,
        startsWith(
          '### Defines the code asks for\n\nFailed: 1 problem.\n\n- "NOPE"',
        ),
      );
    });

    test('needs at least one file', () {
      expect(() => checkDefineReads([], const []), throwsArgumentError);
    });
  });
}
