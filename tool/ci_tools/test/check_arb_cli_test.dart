import 'dart:io';

import 'package:test/test.dart';

/// Runs the command-line tool the way the workflow does.
void main() {
  late Directory temp;

  setUp(() => temp = Directory.systemTemp.createTempSync('check_arb_'));
  tearDown(() => temp.deleteSync(recursive: true));

  void write(String name, String text) {
    File('${temp.path}/$name')
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
  }

  ProcessResult run(
    List<String> arguments, {
    String? summary,
    String? workingDirectory,
  }) {
    final script = File('bin/check_arb.dart').absolute.path;
    return Process.runSync(
      Platform.resolvedExecutable,
      ['run', script, ...arguments],
      environment: {'GITHUB_STEP_SUMMARY': summary ?? ''},
      workingDirectory: workingDirectory,
    );
  }

  test('exit code 0 when the translations agree with the template', () {
    write('app_en.arb', '{"greeting": "Hello {name}"}');
    write('app_de.arb', '{"greeting": "Hallo {name}"}');
    write('app_fr.arb', '{"greeting": "Bonjour {name}"}');

    final result = run([temp.path]);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('Passed: 1 message in 3 files.'));
    expect(
      result.stdout,
      contains('| `${temp.path}/app_en.arb` (template) | 1 | | |'),
    );
  });

  test('exit code 1 when a message has no translation', () {
    write('app_en.arb', '{"greeting": "Hello {name}", "title": "Bookings"}');
    write('app_de.arb', '{"greeting": "Hallo {name}"}');

    final result = run([temp.path]);

    expect(result.exitCode, 1);
    expect(result.stdout, contains('Failed: 1 problem.'));
    expect(
      result.stdout,
      contains('${temp.path}/app_de.arb has no text for 1 message'),
    );
  });

  test('--allow-untranslated lists it and passes', () {
    write('app_en.arb', '{"greeting": "Hello {name}", "title": "Bookings"}');
    write('app_de.arb', '{"greeting": "Hallo {name}"}');

    final result = run(['--allow-untranslated', temp.path]);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('Listed, and not counted as problems:'));
    expect(result.stdout, contains('`title`'));
  });

  test('exit code 1 for a placeholder the template does not have', () {
    write('app_en.arb', '{"greeting": "Hello {name}"}');
    write('app_de.arb', '{"greeting": "Hallo {nmae}"}');

    final result = run([temp.path]);

    expect(result.exitCode, 1);
    expect(result.stdout, contains('uses {nmae}'));
  });

  test('--use-escaping reads quoted braces as text', () {
    write('app_en.arb', '{"hint": "Write \'{name}\'"}');
    write('app_de.arb', '{"hint": "Schreibe \'{name}\' und {name}"}');

    expect(run([temp.path]).exitCode, 0);
    expect(run(['--use-escaping', temp.path]).exitCode, 1);
  });

  test('--template names another template file', () {
    write('intl_de.arb', '{"title": "Buchungen"}');
    write('intl_en.arb', '{"title": "Bookings", "extra": "Extra"}');

    final result = run(['--template', 'intl_de.arb', temp.path]);

    expect(result.exitCode, 1);
    expect(result.stdout, contains('intl_de.arb` (template)'));
    expect(result.stdout, contains('that ${temp.path}/intl_de.arb does not'));
  });

  test('without a directory it reads lib/l10n', () {
    write('lib/l10n/app_en.arb', '{"title": "Bookings"}');
    write('lib/l10n/app_de.arb', '{"title": "Buchungen"}');

    final result = run([], workingDirectory: temp.path);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('| `lib/l10n/app_de.arb` | 1 | 0 | 0 |'));
  });

  test('files that are not .arb and directories are not read', () {
    write('app_en.arb', '{"title": "Bookings"}');
    write('notes.json', 'not json');
    write('generated/app_xx.arb', 'not json');

    final result = run(['${temp.path}/']);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('Passed: 1 message in 1 file.'));
    expect(result.stdout, contains('`${temp.path}/app_en.arb`'));
  });

  test('the report is added to the summary page of the run', () {
    write('app_en.arb', '{"title": "Bookings"}');
    final summary = File('${temp.path}/summary.md')
      ..writeAsStringSync('before\n');

    final result = run([temp.path], summary: summary.path);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(summary.readAsStringSync(), 'before\n${result.stdout}');
  });

  test('exit code 2 without the template file', () {
    write('app_de.arb', '{"title": "Buchungen"}');

    final result = run([temp.path]);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('has no app_en.arb'));
    expect(result.stderr, contains('Usage:'));
  });

  test('exit code 2 for a directory that does not exist', () {
    final result = run(['${temp.path}/nowhere']);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('does not exist'));
  });

  test('exit code 2 for a file that is not JSON, with its path', () {
    write('app_en.arb', '{"title": "Bookings"}');
    write('app_de.arb', '{"title": "Buchungen",}');

    final result = run([temp.path]);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('${temp.path}/app_de.arb is not JSON'));
  });

  test('exit code 2 for wrong arguments', () {
    write('app_en.arb', '{"title": "Bookings"}');

    expect(run(['--template']).exitCode, 2);
    expect(run(['--nope', temp.path]).exitCode, 2);
    expect(run([temp.path, temp.path]).exitCode, 2);
    expect(run(['--template', 'l10n/app_en.arb', temp.path]).exitCode, 2);
  });

  test('--help prints the usage and exits with 0', () {
    final result = run(['--help']);

    expect(result.exitCode, 0);
    expect(result.stdout, contains('Usage: dart run bin/check_arb.dart'));
  });

  test('exit code 1 for a plural without the case other', () {
    write(
      'app_en.arb',
      '{"seats": "{count, plural, one{One seat} other{{count} seats}}"}',
    );
    write('app_de.arb', '{"seats": "{count, plural, one{Ein Platz}}"}');

    final result = run([temp.path]);

    expect(result.exitCode, 1);
    expect(result.stdout, contains('Failed: 1 problem.'));
    expect(
      result.stdout,
      contains(
        '- "seats" in ${temp.path}/app_de.arb has a plural on {count} '
        'without the case `other`',
      ),
    );
    expect(result.stdout, isNot(contains('Ein Platz')));
  });

  test('an @ entry without its message is listed with exit code 0', () {
    write('app_en.arb', '{"title": "Bookings", "@oldTitle": {}}');
    write('app_de.arb', '{"title": "Buchungen"}');

    final result = run([temp.path]);

    expect(result.exitCode, 0, reason: '${result.stderr}');
    expect(result.stdout, contains('Passed: 1 message in 2 files.'));
    expect(result.stdout, contains('Listed, and not counted as problems:'));
    expect(
      result.stdout,
      contains(
        '- ${temp.path}/app_en.arb describes 1 message it does not have: '
        '`@oldTitle`.',
      ),
    );
  });

  test('--help names the case other', () {
    final result = run(['--help']);

    expect(result.exitCode, 0);
    expect(result.stdout, contains('without the case "other"'));
  });
}
