import 'package:ci_tools/defines.dart';
import 'package:test/test.dart';

void main() {
  DefineFile env(String text) => parseEnvDefineFile(text, path: 'prod.env');

  group('parseEnvDefineFile', () {
    test('reads one KEY=value per line', () {
      final file = env('API_URL=https://example.com\nFLAVOUR=prod\n');

      expect(file.path, 'prod.env');
      expect(file.types, {
        'API_URL': DefineType.text,
        'FLAVOUR': DefineType.text,
      });
      expect(file.problems, isEmpty);
    });

    test('empty lines, comment lines and space around a line do not count', () {
      final file = env('\n# the API\n   \n  API_URL = https://example.com  \n');

      expect(file.types.keys, ['API_URL']);
    });

    test('reads a file with Windows line ends', () {
      final file = env('A=1\r\nB=two\r\n');

      expect(file.types, {'A': DefineType.number, 'B': DefineType.text});
    });

    test('an empty text and a file of comments have no keys', () {
      expect(env('').types, isEmpty);
      expect(env('# nothing yet\n').types, isEmpty);
    });

    test('a value without quotes is a number or true/false when it reads '
        'as one', () {
      final file = env('RETRIES=3\nOFFSET=-12\nANALYTICS=true\nDEBUG=false\n');

      expect(file.types, {
        'RETRIES': DefineType.number,
        'OFFSET': DefineType.number,
        'ANALYTICS': DefineType.boolean,
        'DEBUG': DefineType.boolean,
      });
    });

    test('what only looks like a number or true/false is text', () {
      final file = env('TIMEOUT=30s\nRATE=0.5\nANALYTICS=yes\nDEBUG=True\n');

      expect(file.types.values.toSet(), {DefineType.text});
      expect(file.canBeReadAs('TIMEOUT', DefineType.number), isFalse);
      expect(file.canBeReadAs('RATE', DefineType.number), isFalse);
      expect(file.canBeReadAs('ANALYTICS', DefineType.boolean), isFalse);
      expect(file.canBeReadAs('DEBUG', DefineType.boolean), isFalse);
    });

    test('a value in quotes is text that can still be read as what it '
        'says', () {
      final file = env('BUILD="123"\nANALYTICS=\'true\'\nNAME=`7`\n');

      expect(file.types.values.toSet(), {DefineType.text});
      expect(file.canBeReadAs('BUILD', DefineType.number), isTrue);
      expect(file.canBeReadAs('ANALYTICS', DefineType.boolean), isTrue);
      expect(file.canBeReadAs('NAME', DefineType.number), isTrue);
      expect(file.canBeReadAs('BUILD', DefineType.boolean), isFalse);
    });

    test('an empty value is text', () {
      final file = env('SENTRY_DSN=\nOTHER=""\nTHIRD= # not set here\n');

      expect(file.types.values.toSet(), {DefineType.text});
      expect(file.types, hasLength(3));
      expect(file.problems, isEmpty);
    });

    test('a # after a value starts a comment', () {
      final file = env(
        'RETRIES=3 # per request\nLIMIT=5#hard\nON="true" # x\n',
      );

      expect(file.types['RETRIES'], DefineType.number);
      expect(file.types['LIMIT'], DefineType.number);
      expect(file.canBeReadAs('ON', DefineType.boolean), isTrue);
      expect(file.problems, isEmpty);
    });

    test('a # and a = inside quotes belong to the value', () {
      final file = env('COLOUR="#30"\nQUERY="a=1"\n');

      expect(file.types.values.toSet(), {DefineType.text});
      // "#30" is not a number, so the # was kept.
      expect(file.canBeReadAs('COLOUR', DefineType.number), isFalse);
      expect(file.problems, isEmpty);
    });

    test('a quote inside a value does not end it', () {
      // The value is 1" # "2, not 1.
      final file = env('A="1" # "2"\n');

      expect(file.types['A'], DefineType.text);
      expect(file.canBeReadAs('A', DefineType.number), isFalse);
    });

    test('a value with a space and no quotes is kept whole', () {
      final file = env('TITLE=My app\nCOUNT=1 2\n');

      expect(file.types, {'TITLE': DefineType.text, 'COUNT': DefineType.text});
      expect(file.canBeReadAs('COUNT', DefineType.number), isFalse);
      expect(file.problems, isEmpty);
    });

    test('a space and a # without quotes is a problem: the comment becomes '
        'part of the value', () {
      final file = env('A=1\nTITLE=My app # shown in the header\n');

      expect(file.types['TITLE'], DefineType.text);
      expect(file.problems, [
        '"TITLE" in prod.env, line 2, has a value with a space and a # and '
            'no quotes. Flutter keeps the rest of the line, the comment '
            'included. Put the value in quotes.',
      ]);
    });

    test('a key that is there twice is a problem, and the later line '
        'wins', () {
      final file = env('RETRIES="3"\n\nRETRIES=three\n');

      expect(file.problems, [
        '"RETRIES" is in prod.env twice, in lines 1 and 3. '
            'The later line wins.',
      ]);
      expect(file.types, {'RETRIES': DefineType.text});
      expect(file.canBeReadAs('RETRIES', DefineType.number), isFalse);
    });

    test('a line that is not KEY=value names the line and not its text', () {
      for (final text in [
        'A=1\nexport TOKEN=s3cret',
        'A=1\nTOKEN s3cret',
        'A=1\n9LIVES=s3cret',
        'A=1\nAPI-URL=s3cret',
        'A=1\n=s3cret',
      ]) {
        expect(
          () => env(text),
          throwsA(
            isA<FormatException>().having(
              (e) => e.message,
              'message',
              allOf(
                startsWith('prod.env, line 2 is not KEY=value.'),
                isNot(contains('s3cret')),
              ),
            ),
          ),
          reason: text,
        );
      }
    });

    test('a value over several lines is refused, as Flutter refuses it', () {
      expect(
        () => env('KEY="""\nfirst\n"""\n'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('line 1: the value of "KEY" starts with """'),
          ),
        ),
      );
    });

    test('never keeps or reports a value', () {
      final file = env('TOKEN=s3cret\nTOKEN=s3cret two # s3cret\n');

      expect(file.problems, hasLength(2));
      expect(file.problems.join(), isNot(contains('s3cret')));
    });
  });

  group('readDefineFile', () {
    test('text that starts with { is JSON, whatever the file is called', () {
      final file = readDefineFile('  {"RETRIES": 3}', path: 'config/prod');

      expect(file.types, {'RETRIES': DefineType.number});
    });

    test('everything else is read as KEY=value', () {
      final file = readDefineFile('RETRIES=3\n', path: 'config/prod.env');

      expect(file.types, {'RETRIES': DefineType.number});
    });

    test('a .json file with a mistake gets a message about JSON', () {
      expect(
        () => readDefineFile('[]', path: 'prod.json'),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains('must be one JSON object'),
          ),
        ),
      );
    });
  });

  group('with other files', () {
    test('.env files are compared like JSON files', () {
      final result = checkDefineFiles([
        parseEnvDefineFile('API_URL=a\nRETRIES=3\n', path: 'dev.env'),
        parseEnvDefineFile('API_URL=b\nRETRIES=three\n', path: 'prod.env'),
      ]);

      expect(result.problems, [
        '"RETRIES" is a number in dev.env and text in prod.env.',
      ]);
    });

    test('a JSON file and a .env file can agree', () {
      final result = checkDefineFiles([
        parseDefineFile(
          '{"API_URL": "a", "RETRIES": 3, "ANALYTICS": true, "BUILD": "7"}',
          path: 'dev.json',
        ),
        parseEnvDefineFile(
          'API_URL=b\nRETRIES=5\nANALYTICS=false\nBUILD="8"\n',
          path: 'prod.env',
        ),
      ]);

      expect(result.problems, isEmpty);
    });
  });
}
