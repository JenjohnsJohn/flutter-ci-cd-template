import 'dart:io';

import 'package:test/test.dart';

/// Runs the command-line tool the way the workflow does.
void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('check_defines_'));
  tearDown(() => temp.deleteSync(recursive: true));

  String write(String name, String text) {
    final file = File('${temp.path}/$name')..writeAsStringSync(text);
    return file.path;
  }

  ProcessResult run(List<String> arguments, {String? summary}) {
    return Process.runSync(
      Platform.resolvedExecutable,
      ['run', 'bin/check_defines.dart', ...arguments],
      environment: {'GITHUB_STEP_SUMMARY': summary ?? ''},
    );
  }

  test('exit code 0 when the files agree', () {
    final dev = write('dev.json', '{"API_URL": "http://localhost"}');
    final prod = write('prod.json', '{"API_URL": "https://example.com"}');

    final result = run([dev, prod]);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('Passed: 1 key in 2 files.'));
  });

  test('exit code 1 when a key is missing, and the report says where', () {
    final dev = write('dev.json', '{"API_URL": "a", "SENTRY_DSN": "b"}');
    final prod = write('prod.json', '{"API_URL": "a"}');

    final result = run([dev, prod]);

    expect(result.exitCode, 1);
    expect(result.stdout, contains('Failed: 1 problem.'));
    expect(result.stdout, contains('"SENTRY_DSN" is in $dev but not in $prod'));
  });

  test('--optional lets a key be missing', () {
    final dev = write('dev.json', '{"API_URL": "a", "DEBUG_MENU": true}');
    final prod = write('prod.json', '{"API_URL": "a"}');

    expect(run([dev, prod]).exitCode, 1);
    expect(run(['--optional', 'DEBUG_MENU', dev, prod]).exitCode, 0);
  });

  test('exit code 1 for a value the app cannot read', () {
    final result = run([write('dev.json', '{"HOSTS": ["a"]}')]);

    expect(result.exitCode, 1);
    expect(result.stdout, contains('is a list'));
  });

  test('does not print a value', () {
    final dev = write('dev.json', '{"TOKEN": "s3cret", "A": 1}');
    final prod = write('prod.json', '{"TOKEN": "s3cret-too"}');

    final result = run([dev, prod]);

    expect(result.exitCode, 1);
    expect('${result.stdout}${result.stderr}', isNot(contains('s3cret')));
  });

  test('appends the report to the GitHub summary', () {
    final summary = File('${temp.path}/summary.md')
      ..writeAsStringSync('earlier step\n');

    run([write('dev.json', '{"A": "x"}')], summary: summary.path);

    final text = summary.readAsStringSync();
    expect(text, startsWith('earlier step\n'));
    expect(text, contains('### Define files'));
  });

  test('exit code 2 for wrong arguments or a missing file', () {
    final dev = write('dev.json', '{}');

    expect(run([]).exitCode, 2, reason: 'a file is required');
    expect(run(['--optional']).exitCode, 2);
    expect(run(['--nope', dev]).exitCode, 2);
    expect(run([dev, dev]).exitCode, 2, reason: 'the same file twice');
    expect(run(['${temp.path}/missing.json']).exitCode, 2);
  });

  test('exit code 2 for a file that is not a JSON object', () {
    final broken = run([write('dev.json', '{"A": 1,}')]);
    expect(broken.exitCode, 2);
    expect(broken.stderr, contains('is not JSON'));

    final list = run([write('dev.json', '[]')]);
    expect(list.exitCode, 2);
    expect(list.stderr, contains('must be one JSON object'));
  });

  test('reads .env files, and JSON and .env files together', () {
    final dev = write(
      'dev.env',
      '# local\nAPI_URL=http://localhost\nRETRIES=3\n',
    );
    final prod = write('prod.env', 'API_URL="https://example.com" # live\n');
    final staging = write('staging.json', '{"API_URL": "x", "RETRIES": 5}');

    final result = run([dev, prod, staging]);

    expect(result.exitCode, 1);
    expect(result.stdout, contains('Failed: 1 problem.'));
    expect(result.stdout, contains('"RETRIES" is in $dev but not in $prod'));
    expect(
      result.stdout,
      contains('| `RETRIES` | number | missing | number |'),
    );
  });

  test('exit code 2 for a .env line that is not KEY=value', () {
    final result = run([write('dev.env', 'API_URL=a\nexport TOKEN=s3cret\n')]);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('dev.env, line 2 is not KEY=value'));
    expect(result.stderr, isNot(contains('s3cret')));
  });

  test('--source reads a number from a .env file', () {
    final dev = write('dev.env', 'RETRIES=3\n');
    final prod = write('prod.env', 'RETRIES=three\n');
    File('${temp.path}/lib/net.dart')
      ..createSync(recursive: true)
      ..writeAsStringSync("const r = int.fromEnvironment('RETRIES');");

    final result = run(['--source', '${temp.path}/lib', dev, prod]);

    expect(result.exitCode, 1);
    expect(
      result.stdout,
      contains('"RETRIES" is a number in $dev and text in $prod.'),
    );
    expect(
      result.stdout,
      contains('with int.fromEnvironment, but its value in $prod is text'),
    );
  });

  group('--source', () {
    String source(String name, String text) {
      final file = File('${temp.path}/lib/$name')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
      return file.path;
    }

    test('exit code 0 when the code asks only for keys of the files', () {
      final dev = write('dev.json', '{"API_URL": "a", "RETRIES": 3}');
      source('config.dart', "const a = String.fromEnvironment('API_URL');");
      source('src/net.dart', "const b = int.fromEnvironment('RETRIES');");

      final result = run(['--source', '${temp.path}/lib', dev]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Passed: 2 keys in 1 file.'));
      expect(result.stdout, contains('### Defines the code asks for'));
      expect(result.stdout, contains('Passed: 2 keys in 2 calls.'));
      expect(result.stdout, contains('`${temp.path}/lib/src/net.dart:1`'));
    });

    test('exit code 1 when the code asks for a key that no file has', () {
      final dev = write('dev.json', '{"API_URL": "a"}');
      source('config.dart', "\nconst a = String.fromEnvironment('API_URI');");

      final result = run(['--source', '${temp.path}/lib', dev]);

      expect(result.exitCode, 1);
      expect(result.stdout, contains('Passed: 1 key in 1 file.'));
      expect(
        result.stdout,
        contains(
          '"API_URI" is read in ${temp.path}/lib/config.dart:2 '
          'with String.fromEnvironment and is in no define file.',
        ),
      );
    });

    test('exit code 1 when the files disagree and the code is fine', () {
      final dev = write('dev.json', '{"A": "a", "B": "b"}');
      final prod = write('prod.json', '{"A": "a"}');
      source('config.dart', "const a = String.fromEnvironment('A');");

      final result = run(['--source', '${temp.path}/lib', dev, prod]);

      expect(result.exitCode, 1);
      expect(result.stdout, contains('Passed: 1 key in 1 call.'));
    });

    test('--optional also covers a key that is in no file', () {
      final dev = write('dev.json', '{"API_URL": "a"}');
      final lib = '${temp.path}/lib';
      source('config.dart', "const a = bool.fromEnvironment('DEBUG_MENU');");

      expect(run(['--source', lib, dev]).exitCode, 1);
      expect(
        run(['--optional', 'DEBUG_MENU', '--source', lib, dev]).exitCode,
        0,
      );
    });

    test('takes one file, and several paths', () {
      final dev = write('dev.json', '{"A": "a"}');
      final one = source('one.dart', "const a = String.fromEnvironment('A');");
      final two = source('two.dart', "const b = String.fromEnvironment('B');");

      expect(run(['--source', one, dev]).exitCode, 0);
      expect(run(['--source', one, '--source', two, dev]).exitCode, 1);
    });

    test(
      'reads only Dart files and skips directories that start with a dot',
      () {
        final dev = write('dev.json', '{"A": "a"}');
        source('notes.md', "String.fromEnvironment('IN_NOTES')");
        source(
          '.dart_tool/gen.dart',
          "const x = int.fromEnvironment('HIDDEN');",
        );
        source('a.dart', "const a = String.fromEnvironment('A');");

        final result = run(['--source', '${temp.path}/lib', dev]);

        expect(result.exitCode, 0, reason: '${result.stdout}');
        expect(result.stdout, isNot(contains('IN_NOTES')));
        expect(result.stdout, isNot(contains('HIDDEN')));
      },
    );

    test('the second report goes to the summary as well', () {
      final dev = write('dev.json', '{"A": "a"}');
      source('a.dart', "const a = String.fromEnvironment('A');");
      final summary = '${temp.path}/summary.md';

      run(['--source', '${temp.path}/lib', dev], summary: summary);

      final text = File(summary).readAsStringSync();
      expect(text, contains('### Define files'));
      expect(text, contains('### Defines the code asks for'));
    });

    test('exit code 2 without a value or for a path that does not exist', () {
      final dev = write('dev.json', '{}');

      expect(run([dev, '--source']).exitCode, 2);
      final missing = run(['--source', '${temp.path}/nope', dev]);
      expect(missing.exitCode, 2);
      expect(missing.stderr, contains('does not exist'));
    });
  });

  test('--help prints the usage', () {
    final result = run(['--help']);

    expect(result.exitCode, 0);
    expect(result.stdout, contains('Usage: dart run bin/check_defines.dart'));
  });
}
