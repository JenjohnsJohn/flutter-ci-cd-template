import 'dart:io';

import 'package:test/test.dart';

/// Runs the command-line tool the way a release workflow does.
void main() {
  late Directory temp;

  setUp(() {
    temp = Directory.systemTemp.createTempSync('check_release_');
    File(
      '${temp.path}/pubspec.yaml',
    ).writeAsStringSync('name: app\nversion: 1.4.0+37\n');
    File('${temp.path}/CHANGELOG.md').writeAsStringSync(
      '## 1.4.0\n\n- Something new.\n\n## 1.3.0\n\n- Older.\n',
    );
  });
  tearDown(() => temp.deleteSync(recursive: true));

  ProcessResult run(List<String> arguments, {String refName = ''}) {
    return Process.runSync(
      Platform.resolvedExecutable,
      [
        'run',
        'bin/check_release.dart',
        '--pubspec',
        '${temp.path}/pubspec.yaml',
        '--changelog',
        '${temp.path}/CHANGELOG.md',
        ...arguments,
      ],
      environment: {'GITHUB_REF_NAME': refName},
    );
  }

  test('exit code 0 and the release notes on stdout', () {
    final result = run(['--tag', 'v1.4.0']);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, '- Something new.\n');
  });

  test('takes the tag from GITHUB_REF_NAME', () {
    final result = run([], refName: 'v1.4.0');

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, '- Something new.\n');
  });

  test('--notes writes the release notes to a file', () {
    final notes = File('${temp.path}/notes.md');

    final result = run(['--tag', 'v1.4.0', '--notes', notes.path]);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(notes.readAsStringSync(), '- Something new.\n');
  });

  test('exit code 1 and every problem on stderr', () {
    final result = run(['--tag', 'v1.5.0']);

    expect(result.exitCode, 1);
    expect(result.stdout, isEmpty);
    expect(
      result.stderr,
      allOf(
        contains('v1.5.0 cannot be released yet'),
        contains('- The tag says 1.5.0, the pubspec says 1.4.0.'),
        contains('- The changelog has no "## 1.5.0" section.'),
      ),
    );
  });

  test('exit code 1 for a tag that is not a version', () {
    expect(run(['--tag', 'nightly']).exitCode, 1);
  });

  test('exit code 2 for wrong arguments or a missing file', () {
    expect(run([]).exitCode, 2, reason: 'no tag anywhere');
    expect(run(['--tag']).exitCode, 2);
    expect(run(['--nope', 'x']).exitCode, 2);
    expect(run(['v1.4.0']).exitCode, 2);
    expect(
      run([
        '--tag',
        'v1.4.0',
        '--changelog',
        '${temp.path}/missing.md',
      ]).exitCode,
      2,
    );
  });
}
