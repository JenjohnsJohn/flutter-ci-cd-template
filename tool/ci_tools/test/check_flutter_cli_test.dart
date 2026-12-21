import 'dart:convert';
import 'dart:io';

import 'package:test/test.dart';

/// Runs the command-line tool the way a scheduled workflow does.
void main() {
  late Directory temp;
  late String releases;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('check_flutter_');
    releases = '${temp.path}/releases.json';
    File(releases).writeAsStringSync(
      jsonEncode({
        'current_release': {'stable': 'abc'},
        'releases': [
          {
            'hash': 'abc',
            'channel': 'stable',
            'version': '3.50.3',
            'dart_sdk_version': '3.14.4',
            'release_date': '2026-12-15T08:00:34.000000Z',
          },
          {'hash': 'def', 'channel': 'stable', 'version': '3.50.2'},
        ],
      }),
    );
  });
  tearDown(() => temp.deleteSync(recursive: true));

  ProcessResult run(List<String> arguments, {String summary = ''}) {
    return Process.runSync(
      Platform.resolvedExecutable,
      ['run', 'bin/check_flutter.dart', ...arguments],
      environment: {'GITHUB_STEP_SUMMARY': summary},
    );
  }

  test('exit code 0 when the pinned version is the newest stable', () {
    final result = run(['--pinned', '3.50.3', releases]);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, 'Flutter 3.50.3 is the newest stable.\n');
  });

  test('exit code 1 and an issue title when a newer stable is out', () {
    final result = run(['--pinned', '3.50.2', releases]);

    expect(result.exitCode, 1);
    expect(result.stdout, 'Flutter 3.50.3 is out (pinned: 3.50.2)\n');
  });

  test('writes the report to a file and to the run summary', () {
    final report = '${temp.path}/report.md';
    final summary = '${temp.path}/summary.md';
    File(summary).writeAsStringSync('Earlier step\n');

    final result = run([
      '--pinned',
      '3.50.2',
      '--report',
      report,
      releases,
    ], summary: summary);

    expect(result.exitCode, 1);
    final text = File(report).readAsStringSync();
    expect(text, startsWith('Flutter **3.50.3** is the newest stable'));
    expect(text, contains('This project pins **3.50.2**.'));
    expect(
      File(summary).readAsStringSync(),
      'Earlier step\n### Flutter version\n\n$text',
    );
  });

  test('exit code 2 without --pinned', () {
    final result = run([releases]);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('--pinned is required'));
    expect(result.stderr, contains('Usage:'));
  });

  test('exit code 2 for a pinned version that is not a version', () {
    final result = run(['--pinned', 'stable', releases]);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('"stable" is not a Flutter version'));
  });

  test('exit code 2 for a missing or unreadable releases file', () {
    final missing = run(['--pinned', '3.50.2', '${temp.path}/nothing.json']);
    expect(missing.exitCode, 2);
    expect(missing.stderr, contains('does not exist'));

    File(releases).writeAsStringSync('<html>Service unavailable</html>');
    final broken = run(['--pinned', '3.50.2', releases]);
    expect(broken.exitCode, 2);
    expect(broken.stderr, contains('The releases file is not JSON'));
  });

  test('exit code 2 for an unknown argument and for no file', () {
    expect(run(['--pinned', '3.50.2', '--nope', 'x']).exitCode, 2);
    expect(run(['--pinned', '3.50.2']).exitCode, 2);
  });

  test('--help prints the usage and exits with 0', () {
    final result = run(['--help']);

    expect(result.exitCode, 0);
    expect(result.stdout, contains('Usage:'));
  });
}
