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

  group('--min-file', () {
    const full =
        'SF:lib/b.dart\nDA:1,1\nDA:2,1\nDA:3,1\nDA:4,1\nend_of_record\n';

    test('exit code 1 for a file below it although the total passes', () {
      final path = report('$half$full');

      expect(run(['--min', '80', path]).exitCode, 0);

      final result = run(['--min', '80', '--min-file', '60', path]);
      expect(result.exitCode, 1);
      expect(result.stdout, contains('Passed: 83.3 % of 6 lines'));
      expect(result.stdout, contains('Failed: 1 file is below 60.0 %'));
    });

    test('exit code 0 when every file reaches it', () {
      final result = run([
        '--min',
        '80',
        '--min-file',
        '50',
        report('$half$full'),
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Passed: no file is below 50.0 %'));
    });

    test('does not judge an excluded file', () {
      final arguments = [
        '--min',
        '0',
        '--min-file',
        '60',
        report('$half$full'),
      ];

      expect(run(arguments).exitCode, 1);
      expect(run(['--exclude', 'lib/a.dart', ...arguments]).exitCode, 0);
    });

    test('exit code 2 for a value that is not a percentage', () {
      final path = report(half);

      expect(run(['--min', '1', '--min-file', 'x', path]).exitCode, 2);
      expect(run(['--min', '1', '--min-file', '-1', path]).exitCode, 2);
      expect(run(['--min', '1', '--min-file', '101', path]).exitCode, 2);
      expect(run(['--min', '1', path, '--min-file']).exitCode, 2);
      expect(run(['--min-file', '50', path]).exitCode, 2, reason: '--min');

      final result = run(['--min', '1', '--min-file', 'NaN', path]);
      expect(result.exitCode, 2);
      expect(result.stderr, contains('--min-file must be a number'));
    });
  });

  group('--source', () {
    Directory sources(List<String> files, {String name = 'lib'}) {
      for (final file in files) {
        File('${temp.path}/$name/$file')
          ..createSync(recursive: true)
          ..writeAsStringSync('void main() {}\n');
      }
      return Directory('${temp.path}/$name');
    }

    // The report has whole paths, like one made from a `dart test` run.
    String reportFor(List<String> files) => report(
      [
        for (final file in files)
          'SF:${temp.path}/lib/$file\nDA:1,1\nend_of_record\n',
      ].join(),
    );

    test('lists the Dart files that are not in the report', () {
      final lib = sources([
        'a.dart',
        'src/b.dart',
        'src/deep/c.dart',
        'src/notes.md',
        'src/d.g.dart',
        '.hidden/e.dart',
      ]);

      final result = run([
        '--min',
        '100',
        '--exclude',
        '**/*.g.dart',
        '--source',
        lib.path,
        reportFor(['a.dart']),
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
        result.stdout,
        contains('Not in the report: 2 files of `${lib.path}`.'),
      );
      expect(
        result.stdout,
        endsWith(
          '- `${lib.path}/src/b.dart`\n'
          '- `${lib.path}/src/deep/c.dart`\n',
        ),
      );
    });

    test('says so when every file is in the report', () {
      final lib = sources(['a.dart', 'src/b.dart']);

      final result = run([
        '--min',
        '100',
        '--source',
        '${lib.path}/',
        reportFor(['a.dart', 'src/b.dart']),
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
        result.stdout,
        endsWith('Every file of `${lib.path}` is in the report.\n'),
      );
    });

    test('takes several directories', () {
      final lib = sources(['a.dart']);
      final bin = sources(['tool.dart'], name: 'bin');

      final result = run([
        '--min',
        '0',
        '--source',
        lib.path,
        '--source',
        bin.path,
        reportFor(['a.dart']),
      ]);

      expect(
        result.stdout,
        contains('1 file of `${lib.path}` and `${bin.path}`.'),
      );
      expect(result.stdout, endsWith('- `${bin.path}/tool.dart`\n'));
    });

    test('the exit code still follows the minimum alone', () {
      final lib = sources(['a.dart', 'new.dart']);
      final path = report('SF:${temp.path}/lib/a.dart\nDA:1,1\nDA:2,0\n');

      expect(run(['--min', '50', '--source', lib.path, path]).exitCode, 0);
      expect(run(['--min', '51', '--source', lib.path, path]).exitCode, 1);
    });

    test('nothing is listed without it', () {
      sources(['new.dart']);

      final result = run([
        '--min',
        '0',
        reportFor(['a.dart']),
      ]);

      expect(result.stdout, isNot(contains('report')));
    });

    test('exit code 2 for a directory that is not there', () {
      final path = report(half);

      final result = run(['--min', '1', '--source', '${temp.path}/no', path]);
      expect(result.exitCode, 2);
      expect(result.stderr, contains('${temp.path}/no is not a directory'));

      final file = File('${temp.path}/file.dart')..writeAsStringSync('');
      expect(run(['--min', '1', '--source', file.path, path]).exitCode, 2);
      expect(run(['--min', '1', path, '--source']).exitCode, 2);
    });
  });

  group('files of only directives', () {
    void write(String path, String text) {
      File('${temp.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
    }

    test('are read from the source directory and not listed', () {
      write('lib/a.dart', 'void a() {}\n');
      write('lib/models.dart', "/// The models.\nexport 'src/a.dart';\n");
      write('lib/empty.dart', '');
      write('lib/screen.dart', "import 'a.dart';\nvoid screen() => a();\n");

      final result = run([
        '--min', '1', '--source', '${temp.path}/lib', report(half), //
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Not in the report: 1 file of'));
      expect(result.stdout, contains('lib/screen.dart`'));
      expect(result.stdout, isNot(contains('models.dart')));
      expect(result.stdout, isNot(contains('empty.dart')));
      expect(
        result.stdout,
        contains('Not listed: 2 files that have only directives'),
      );
    });

    test('a file that is not text is listed', () {
      write('lib/a.dart', 'void a() {}\n');
      File('${temp.path}/lib/odd.dart').writeAsBytesSync([0xff, 0xfe, 0x00]);

      final result = run([
        '--min', '1', '--source', '${temp.path}/lib', report(half), //
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('lib/odd.dart`'));
      expect(result.stdout, isNot(contains('only directives')));
    });

    test('are read below a relative directory with ./ and a slash', () {
      // Inside the package, because the tool runs there; .dart_tool is
      // not checked in.
      final lib = Directory('.dart_tool').createTempSync('lib_');
      addTearDown(() => lib.deleteSync(recursive: true));
      File('${lib.path}/a.dart').writeAsStringSync('void a() {}\n');
      File('${lib.path}/models.dart').writeAsStringSync("export 'a.dart';\n");
      final path = report('SF:${lib.path}/a.dart\nDA:1,1\nend_of_record\n');

      final result = run(['--min', '1', '--source', './${lib.path}/', path]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(
        result.stdout,
        contains(
          'Every file of `${lib.path}` is in the report, apart from 1 file',
        ),
      );
    });
  });

  group('--fail-unreported', () {
    void write(String path, String text) {
      File('${temp.path}/$path')
        ..createSync(recursive: true)
        ..writeAsStringSync(text);
    }

    test('exit code 1 for a file that is not in the report', () {
      write('lib/a.dart', 'void a() {}\n');
      write('lib/screen.dart', 'void screen() {}\n');
      final arguments = ['--min', '1', '--source', '${temp.path}/lib'];
      final path = report(half);

      expect(run([...arguments, path]).exitCode, 0);

      final result = run([...arguments, '--fail-unreported', path]);
      expect(result.exitCode, 1);
      expect(result.stdout, contains('Passed: 50.0 % of 2 lines'));
      expect(result.stdout, contains('Failed, not in the report: 1 file of'));
    });

    test('exit code 0 when only a file of exports is missing', () {
      write('lib/a.dart', 'void a() {}\n');
      write('lib/models.dart', "export 'a.dart';\n");

      final result = run([
        '--fail-unreported', '--min', '1', //
        '--source', '${temp.path}/lib', report(half),
      ]);

      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Passed: every file of'));
    });

    test('an excluded file does not fail it', () {
      write('lib/a.dart', 'void a() {}\n');
      write('lib/api.dart', 'abstract interface class Api {}\n');
      final arguments = [
        '--min', '1', '--source', '${temp.path}/lib', '--fail-unreported', //
      ];
      final path = report(half);

      expect(run([...arguments, path]).exitCode, 1);
      expect(run([...arguments, '--exclude', '**/api.dart', path]).exitCode, 0);
    });

    test('a pattern written for the report leaves a source file out', () {
      // The workflow's case: the report was written inside example/ and says
      // lib/a.dart, the directory is given from outside.
      write('example/lib/a.dart', 'void a() {}\n');
      write('example/lib/gen/api.dart', 'void api() {}\n');
      final arguments = [
        '--min', '1', '--fail-unreported', //
        '--source', '${temp.path}/example/lib',
      ];
      final path = report(half);

      final listed = run([...arguments, path]);
      expect(listed.exitCode, 1);
      expect(listed.stdout, contains('example/lib/gen/api.dart'));

      final result = run([...arguments, '--exclude', 'lib/gen/**', path]);
      expect(result.exitCode, 0, reason: '${result.stderr}');
      expect(result.stdout, contains('Passed: every file of'));
    });

    test('exit code 2 without --source', () {
      final result = run(['--min', '1', '--fail-unreported', report(half)]);

      expect(result.exitCode, 2);
      expect(result.stderr, contains('--fail-unreported needs --source'));
    });
  });

  test('--min rejects NaN', () {
    final result = run(['--min', 'NaN', report(half)]);

    expect(result.exitCode, 2);
    expect(result.stderr, contains('--min must be a number'));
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
