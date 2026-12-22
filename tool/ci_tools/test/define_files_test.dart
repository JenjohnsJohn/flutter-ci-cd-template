import 'package:ci_tools/defines.dart';
import 'package:test/test.dart';

void main() {
  DefineFile file(String path, String json) =>
      parseDefineFile(json, path: path);

  group('parseDefineFile', () {
    test('reads text, whole numbers and true/false', () {
      final parsed = file(
        'dev.json',
        '{"API_URL": "https://example.com", "RETRIES": 3, "ANALYTICS": false}',
      );

      expect(parsed.path, 'dev.json');
      expect(parsed.problems, isEmpty);
      expect(parsed.types, {
        'API_URL': DefineType.text,
        'RETRIES': DefineType.number,
        'ANALYTICS': DefineType.boolean,
      });
    });

    test('an empty object and an empty text are fine', () {
      expect(file('a.json', '{}').types, isEmpty);
      expect(file('a.json', '{"SENTRY_DSN": ""}').types, {
        'SENTRY_DSN': DefineType.text,
      });
    });

    test('a list, an object and null are problems of the file', () {
      final parsed = file(
        'dev.json',
        '{"HOSTS": ["a", "b"], "API": {"url": "x"}, "KEY": null, "OK": 1}',
      );

      expect(parsed.types.keys, ['OK']);
      expect(parsed.problems, [
        '"HOSTS" in dev.json is a list. '
            'A define is text, a whole number or true/false.',
        '"API" in dev.json is an object. '
            'A define is text, a whole number or true/false.',
        '"KEY" in dev.json is null. Leave the key out or give it a value.',
      ]);
    });

    test('a number with a fraction is a problem', () {
      final parsed = file('dev.json', '{"RATE": 0.25}');

      expect(parsed.types, isEmpty);
      expect(parsed.problems.single, contains('number with a fraction'));
    });

    test('a key without a name is a problem', () {
      final parsed = file('dev.json', '{" ": "x"}');

      expect(parsed.types, isEmpty);
      expect(parsed.problems, ['dev.json has a key without a name.']);
    });

    test('text that is not JSON names the file', () {
      expect(
        () => file('dev.json', '{"A": 1,}'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            startsWith('dev.json is not JSON: '),
          ),
        ),
      );
    });

    test('JSON that is not an object says what to write', () {
      for (final json in ['[]', '"A=1"', '3', 'null']) {
        expect(
          () => file('dev.json', json),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              contains('dev.json must be one JSON object'),
            ),
          ),
          reason: json,
        );
      }
    });

    test('never keeps or reports a value', () {
      final parsed = file('dev.json', '{"TOKEN": "s3cret", "BAD": ["s3cret"]}');
      final result = checkDefineFiles([parsed]);

      expect(result.problems.join(), isNot(contains('s3cret')));
      expect(result.toMarkdown(), isNot(contains('s3cret')));
    });
  });

  group('checkDefineFiles', () {
    test('passes when every file has the same keys and kinds', () {
      final result = checkDefineFiles([
        file('dev.json', '{"API_URL": "http://localhost", "ANALYTICS": false}'),
        file('prod.json', '{"ANALYTICS": true, "API_URL": "https://x"}'),
      ]);

      expect(result.passed, isTrue);
      expect(result.keys, ['ANALYTICS', 'API_URL']);
    });

    test('one file alone is only checked for its values', () {
      expect(checkDefineFiles([file('dev.json', '{"A": "x"}')]).passed, isTrue);
      expect(
        checkDefineFiles([file('dev.json', '{"A": null}')]).passed,
        isFalse,
      );
    });

    test('a key that one file does not have', () {
      final result = checkDefineFiles([
        file('dev.json', '{"API_URL": "a", "SENTRY_DSN": "b"}'),
        file('staging.json', '{"API_URL": "a", "SENTRY_DSN": "b"}'),
        file('prod.json', '{"API_URL": "a"}'),
      ]);

      expect(result.problems, [
        '"SENTRY_DSN" is in dev.json but not in prod.json. '
            'The app would use its default value there.',
      ]);
    });

    test('a key that only a later file has', () {
      final result = checkDefineFiles([
        file('dev.json', '{}'),
        file('prod.json', '{"API_URL": "a"}'),
      ]);

      expect(result.problems, [
        '"API_URL" is in prod.json but not in dev.json. '
            'The app would use its default value there.',
      ]);
    });

    test('an optional key may be missing', () {
      final files = [
        file('dev.json', '{"API_URL": "a", "DEBUG_MENU": true}'),
        file('prod.json', '{"API_URL": "a"}'),
      ];

      expect(checkDefineFiles(files).passed, isFalse);
      expect(checkDefineFiles(files, optional: {'DEBUG_MENU'}).passed, isTrue);
    });

    test('an optional key still needs the same kind where it is', () {
      final result = checkDefineFiles(
        [
          file('dev.json', '{"DEBUG_MENU": true}'),
          file('staging.json', '{}'),
          file('prod.json', '{"DEBUG_MENU": "no"}'),
        ],
        optional: {'DEBUG_MENU'},
      );

      expect(result.problems, [
        '"DEBUG_MENU" is true/false in dev.json and text in prod.json.',
      ]);
    });

    test('a kind that differs is named with both files', () {
      final result = checkDefineFiles([
        file('dev.json', '{"TIMEOUT": 30, "ANALYTICS": false}'),
        file('prod.json', '{"TIMEOUT": "30", "ANALYTICS": "true"}'),
      ]);

      expect(result.problems, [
        '"ANALYTICS" is true/false in dev.json and text in prod.json.',
        '"TIMEOUT" is a number in dev.json and text in prod.json.',
      ]);
    });

    test('a key that is broken in one file is reported once', () {
      final result = checkDefineFiles([
        file('dev.json', '{"HOSTS": "a,b"}'),
        file('prod.json', '{"HOSTS": ["a", "b"]}'),
      ]);

      expect(result.problems, [
        '"HOSTS" in prod.json is a list. '
            'A define is text, a whole number or true/false.',
      ]);
    });

    test('reports everything at once, files first', () {
      final result = checkDefineFiles([
        file('dev.json', '{"A": "x", "B": 1, "C": null}'),
        file('prod.json', '{"B": "1"}'),
      ]);

      expect(result.problems, hasLength(3));
      expect(result.problems[0], startsWith('"C" in dev.json is null'));
      expect(result.problems[1], startsWith('"A" is in dev.json but not'));
      expect(result.problems[2], startsWith('"B" is a number in dev.json'));
    });

    test('needs at least one file', () {
      expect(() => checkDefineFiles([]), throwsArgumentError);
    });
  });

  group('toMarkdown', () {
    test('a passing report has the verdict and the table', () {
      final result = checkDefineFiles([
        file('config/dev.json', '{"API_URL": "a", "RETRIES": 1}'),
        file('config/prod.json', '{"API_URL": "b", "RETRIES": 3}'),
      ]);

      expect(
        result.toMarkdown(),
        '### Define files\n'
        '\n'
        'Passed: 2 keys in 2 files.\n'
        '\n'
        '| Key | `config/dev.json` | `config/prod.json` |\n'
        '| --- | --- | --- |\n'
        '| `API_URL` | text | text |\n'
        '| `RETRIES` | number | number |\n',
      );
    });

    test('a failing report lists the problems and shows what is missing', () {
      final result = checkDefineFiles([
        file('dev.json', '{"API_URL": "a", "ANALYTICS": false}'),
        file('prod.json', '{"API_URL": "b"}'),
      ]);

      expect(
        result.toMarkdown(),
        '### Define files\n'
        '\n'
        'Failed: 1 problem.\n'
        '\n'
        '- "ANALYTICS" is in dev.json but not in prod.json. '
        'The app would use its default value there.\n'
        '\n'
        '| Key | `dev.json` | `prod.json` |\n'
        '| --- | --- | --- |\n'
        '| `ANALYTICS` | true/false | missing |\n'
        '| `API_URL` | text | text |\n',
      );
    });

    test('no table when no file has a key', () {
      final result = checkDefineFiles([file('dev.json', '{}')]);

      expect(
        result.toMarkdown(),
        '### Define files\n\nPassed: 0 keys in 1 file.\n',
      );
    });
  });
}
