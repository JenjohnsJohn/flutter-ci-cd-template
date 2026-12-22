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

  test('--help prints the usage', () {
    final result = run(['--help']);

    expect(result.exitCode, 0);
    expect(result.stdout, contains('Usage: dart run bin/check_defines.dart'));
  });
}
