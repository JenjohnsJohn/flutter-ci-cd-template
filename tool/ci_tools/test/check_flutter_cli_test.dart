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

  // The script is named by its full path, so a test can start the tool in
  // another directory, the way the workflow starts it in the repository root.
  final script = File('bin/check_flutter.dart').absolute.path;

  ProcessResult run(
    List<String> arguments, {
    String summary = '',
    String? directory,
  }) {
    return Process.runSync(
      Platform.resolvedExecutable,
      ['run', script, ...arguments],
      environment: {'GITHUB_STEP_SUMMARY': summary},
      workingDirectory: directory,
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

  test('reads the pinned version from --version-file', () {
    final versionFile = '${temp.path}/.flutter-version';
    File(versionFile).writeAsStringSync('3.50.3\n');

    final result = run(['--version-file', versionFile, releases]);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, 'Flutter 3.50.3 is the newest stable.\n');
  });

  test('without --pinned it reads .flutter-version where it runs', () {
    File('${temp.path}/.flutter-version').writeAsStringSync('3.50.2\n');
    final report = '${temp.path}/report.md';

    final result = run(['--report', report, releases], directory: temp.path);

    expect(result.exitCode, 1, reason: '${result.stderr}');
    expect(result.stdout, 'Flutter 3.50.3 is out (pinned: 3.50.2)\n');
    expect(
      File(report).readAsStringSync(),
      contains('- [ ] Change the version in `.flutter-version`'),
    );
  });

  test('--pinned wins over the version file', () {
    final versionFile = '${temp.path}/.flutter-version';
    File(versionFile).writeAsStringSync('not a version\n');
    final report = '${temp.path}/report.md';

    final result = run([
      '--pinned',
      '3.50.2',
      '--version-file',
      versionFile,
      '--report',
      report,
      releases,
    ]);

    expect(result.exitCode, 1, reason: '${result.stderr}');
    expect(result.stdout, 'Flutter 3.50.3 is out (pinned: 3.50.2)\n');
    expect(
      File(report).readAsStringSync(),
      contains('- [ ] Change the pinned version where the workflows are'),
    );
  });

  test('exit code 2 without --pinned and without a version file', () {
    final result = run([releases], directory: temp.path);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('.flutter-version does not exist'));
    expect(result.stderr, contains('Usage:'));
  });

  test('exit code 2 for a version file that does not hold a version', () {
    final versionFile = '${temp.path}/.flutter-version';

    File(versionFile).writeAsStringSync('');
    final empty = run(['--version-file', versionFile, releases]);
    expect(empty.exitCode, 2);
    expect(empty.stderr, contains('$versionFile is empty'));

    File(versionFile).writeAsStringSync('v3.50.3\n');
    final withV = run(['--version-file', versionFile, releases]);
    expect(withV.exitCode, 2);
    expect(withV.stderr, contains('Write the version without the v: 3.50.3'));

    final missing = run(['--version-file', '${temp.path}/nothing', releases]);
    expect(missing.exitCode, 2);
    expect(missing.stderr, contains('${temp.path}/nothing does not exist'));
  });

  test('exit code 2 for a pinned version that is not a version', () {
    final result = run(['--pinned', 'stable', releases]);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('"stable" is not a Flutter version'));
  });

  test('exit code 2 for --pinned with text stuck to the version', () {
    final report = '${temp.path}/report.md';

    final result = run([
      '--pinned',
      '3.50.2beta',
      '--report',
      report,
      releases,
    ]);

    expect(result.exitCode, 2);
    expect(result.stdout, isEmpty);
    expect(
      result.stderr,
      startsWith(
        'check_flutter: "3.50.2beta" is not a Flutter version: after 3.50.2 '
        'only a part that starts with - or + can follow, as in '
        '3.52.0-0.2.pre\n',
      ),
    );
    expect(File(report).existsSync(), isFalse);
  });

  test('a prerelease given with --pinned is still taken', () {
    final result = run(['--pinned', '3.52.0-0.2.pre', releases]);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(
      result.stdout,
      'Flutter 3.52.0-0.2.pre is newer than the newest stable, 3.50.3.\n',
    );
  });

  test('a pin ahead of the stable: exit code 0 and the line in the report', () {
    final versionFile = '${temp.path}/.flutter-version';
    File(versionFile).writeAsStringSync('3.50.4\n');
    final report = '${temp.path}/report.md';
    final summary = '${temp.path}/summary.md';
    File(summary).writeAsStringSync('');

    final result = run([
      '--version-file',
      versionFile,
      '--report',
      report,
      releases,
    ], summary: summary);

    const line = 'Flutter 3.50.4 is newer than the newest stable, 3.50.3.';
    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, '$line\n');
    expect(File(report).readAsStringSync(), '$line\n');
    expect(File(summary).readAsStringSync(), '### Flutter version\n\n$line\n');
  });

  test('the numbers of the stable with a part after them: exit code 0', () {
    final result = run(['--pinned', '3.50.3-0.1.pre', releases]);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(
      result.stdout,
      'Flutter 3.50.3-0.1.pre has the numbers of the newest stable, 3.50.3.\n',
    );
  });

  test('space and a line end around --pinned do not count', () {
    final result = run(['--pinned', ' 3.50.2\n', releases]);

    expect(result.exitCode, 1, reason: '${result.stderr}');
    expect(result.stdout, 'Flutter 3.50.3 is out (pinned: 3.50.2)\n');
  });

  test('exit code 2 for --pinned of only spaces, and no file stands in', () {
    File('${temp.path}/.flutter-version').writeAsStringSync('3.50.3\n');

    final result = run(['--pinned', ' \t', releases], directory: temp.path);

    expect(result.exitCode, 2);
    expect(result.stdout, isEmpty);
    expect(
      result.stderr,
      startsWith(
        'check_flutter: The pinned version is nothing but spaces. '
        'Give a version such as 3.50.3\n',
      ),
    );
  });

  for (final entry in const {
    'a space inside': '3.50.2 and more',
    'a second line': '3.50.2\n3.50.3',
    'a line that names an output': '3.50.2\nup-to-date=true',
  }.entries) {
    test('exit code 2 for --pinned with ${entry.key}, and no title', () {
      final report = '${temp.path}/report.md';

      final result = run([
        '--pinned',
        entry.value,
        '--report',
        report,
        releases,
      ]);

      expect(result.exitCode, 2);
      expect(result.stdout, isEmpty);
      expect(
        result.stderr,
        startsWith(
          'check_flutter: The pinned version must be one version such as '
          '3.50.3, without a space or a line end inside it\n',
        ),
      );
      expect(result.stderr, isNot(contains('up-to-date')));
      expect(File(report).existsSync(), isFalse);
    });
  }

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
