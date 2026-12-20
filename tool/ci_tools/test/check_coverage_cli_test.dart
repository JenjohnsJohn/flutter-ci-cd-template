import 'dart:io';

import 'package:test/test.dart';

/// Runs the command-line tool the way the workflow does.
void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('check_coverage_'));
  tearDown(() => temp.deleteSync(recursive: true));

  String report(String text) {
    final file = File('${temp.path}/lcov.info')..writeAsStringSync(text);
    return file.path;
  }

  ProcessResult run(List<String> arguments, {String? summary}) {
    return Process.runSync(
      Platform.resolvedExecutable,
      ['run', 'bin/check_coverage.dart', ...arguments],
      environment: {'GITHUB_STEP_SUMMARY': summary ?? ''},
    );
  }

  const half = 'SF:lib/a.dart\nDA:1,1\nDA:2,0\nend_of_record\n';

  test('exit code 0 when the minimum is reached', () {
    final result = run(['--min', '50', report(half)]);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('Passed: 50.0 % of 2 lines'));
  });

  test('exit code 1 below the minimum', () {
    final result = run(['--min', '51', report(half)]);

    expect(result.exitCode, 1);
    expect(result.stdout, contains('Failed: 50.0 %'));
  });

  test('--exclude leaves files out', () {
    final path = report('${half}SF:lib/a.g.dart\nDA:1,0\nend_of_record\n');

    expect(run(['--min', '50', path]).exitCode, 1);
    expect(run(['--min', '50', '--exclude', '**/*.g.dart', path]).exitCode, 0);
  });

  test('appends the report to the GitHub summary', () {
    final summary = File('${temp.path}/summary.md')
      ..writeAsStringSync('earlier step\n');

    run(['--min', '50', report(half)], summary: summary.path);

    final text = summary.readAsStringSync();
    expect(text, startsWith('earlier step\n'));
    expect(text, contains('### Coverage'));
  });

  test('exit code 2 for wrong arguments or a missing report', () {
    final path = report(half);

    expect(run([path]).exitCode, 2, reason: '--min is required');
    expect(run(['--min', 'x', path]).exitCode, 2);
    expect(run(['--min', '101', path]).exitCode, 2);
    expect(run(['--min']).exitCode, 2);
    expect(run(['--nope', path]).exitCode, 2);
    expect(run(['--min', '1', path, path]).exitCode, 2);
    expect(run(['--min', '1', '${temp.path}/missing.info']).exitCode, 2);
  });

  test('exit code 2 for a report that cannot be read', () {
    final result = run(['--min', '1', report('DA:1,1\n')]);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('DA before SF'));
  });
}
