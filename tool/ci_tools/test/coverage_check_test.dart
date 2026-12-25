import 'package:ci_tools/coverage.dart';
import 'package:test/test.dart';

void main() {
  const a = FileCoverage('lib/a.dart', found: 10, hit: 10);
  const b = FileCoverage('lib/b.dart', found: 10, hit: 5);
  const generated = FileCoverage('lib/b.g.dart', found: 80, hit: 0);

  group('checkCoverage', () {
    test('adds up the lines of all files', () {
      final result = checkCoverage([a, b], minimum: 75);

      expect(result.found, 20);
      expect(result.hit, 15);
      expect(result.percent, 75);
      expect(result.passed, isTrue);
    });

    test('fails below the minimum', () {
      expect(checkCoverage([a, b], minimum: 75.1).passed, isFalse);
    });

    test('leaves out excluded files', () {
      final all = checkCoverage([a, b, generated], minimum: 75);
      final withoutGenerated = checkCoverage(
        [a, b, generated],
        minimum: 75,
        exclude: [Glob('**/*.g.dart')],
      );

      expect(all.passed, isFalse);
      expect(all.excluded, 0);
      expect(withoutGenerated.passed, isTrue);
      expect(withoutGenerated.excluded, 1);
      expect(withoutGenerated.files.map((file) => file.path), [
        'lib/b.dart',
        'lib/a.dart',
      ]);
    });

    test('does not pass because of rounding', () {
      // 1999 of 2500 lines = 79.96 %, shown as 80.0 %.
      const file = FileCoverage('lib/a.dart', found: 2500, hit: 1999);
      final result = checkCoverage([file], minimum: 80);

      expect(result.passed, isFalse);
      expect(result.toMarkdown(), contains('Failed: 80.0 %'));
    });

    test('passes when nothing counts', () {
      final result = checkCoverage([], minimum: 100);

      expect(result.percent, 100);
      expect(result.passed, isTrue);
    });

    test('sorts the least covered file first, then by path', () {
      const c = FileCoverage('lib/c.dart', found: 4, hit: 2);
      final result = checkCoverage([a, c, b], minimum: 0);

      expect(result.files.map((file) => file.path), [
        'lib/b.dart',
        'lib/c.dart',
        'lib/a.dart',
      ]);
    });

    test('rejects a minimum outside 0 to 100', () {
      expect(() => checkCoverage([a], minimum: -1), throwsArgumentError);
      expect(() => checkCoverage([a], minimum: 100.5), throwsArgumentError);
    });
  });

  group('a minimum for a single file', () {
    const c = FileCoverage('lib/c.dart', found: 10, hit: 4);

    test('fails for a file below it although the total passes', () {
      final result = checkCoverage([a, b], minimum: 75, fileMinimum: 60);

      expect(result.totalPassed, isTrue);
      expect(result.belowFileMinimum, [b]);
      expect(result.passed, isFalse);
    });

    test('passes when every file reaches it', () {
      final result = checkCoverage([a, b], minimum: 75, fileMinimum: 50);

      expect(result.belowFileMinimum, isEmpty);
      expect(result.passed, isTrue);
    });

    test('does not rescue a total that is too low', () {
      final result = checkCoverage([a, b], minimum: 80, fileMinimum: 50);

      expect(result.totalPassed, isFalse);
      expect(result.belowFileMinimum, isEmpty);
      expect(result.passed, isFalse);
    });

    test('without it no file is judged by itself', () {
      const untested = FileCoverage('lib/d.dart', found: 1, hit: 0);
      final result = checkCoverage([a, a, a, untested], minimum: 90);

      expect(result.fileMinimum, isNull);
      expect(result.belowFileMinimum, isEmpty);
      expect(result.passed, isTrue);
    });

    test('lists the files below it least covered first', () {
      final result = checkCoverage([b, a, c], minimum: 0, fileMinimum: 60);

      expect(result.belowFileMinimum, [c, b]);
      expect(() => result.belowFileMinimum.add(a), throwsUnsupportedError);
    });

    test('compares line counts, not a rounded percentage', () {
      // 1999 of 2500 lines = 79.96 %, shown as 80.0 %.
      const file = FileCoverage('lib/a.dart', found: 2500, hit: 1999);
      const exact = FileCoverage('lib/b.dart', found: 2500, hit: 2000);
      final result = checkCoverage([file, exact], minimum: 0, fileMinimum: 80);

      expect(result.belowFileMinimum, [file]);
    });

    test('leaves a file without executable lines alone', () {
      const empty = FileCoverage('lib/types.dart', found: 0, hit: 0);
      final result = checkCoverage([empty], minimum: 0, fileMinimum: 100);

      expect(result.belowFileMinimum, isEmpty);
      expect(result.passed, isTrue);
    });

    test('does not judge an excluded file', () {
      final result = checkCoverage(
        [a, generated],
        minimum: 0,
        fileMinimum: 50,
        exclude: [Glob('**/*.g.dart')],
      );

      expect(result.belowFileMinimum, isEmpty);
      expect(result.passed, isTrue);
    });

    test('zero is below nothing, 100 asks for every line', () {
      const untested = FileCoverage('lib/d.dart', found: 3, hit: 0);
      const almost = FileCoverage('lib/e.dart', found: 100, hit: 99);

      expect(
        checkCoverage([untested], minimum: 0, fileMinimum: 0).passed,
        isTrue,
      );
      expect(
        checkCoverage(
          [a, almost],
          minimum: 0,
          fileMinimum: 100,
        ).belowFileMinimum,
        [almost],
      );
    });

    test('rejects a value outside 0 to 100', () {
      expect(
        () => checkCoverage([a], minimum: 0, fileMinimum: -1),
        throwsArgumentError,
      );
      expect(
        () => checkCoverage([a], minimum: 0, fileMinimum: 100.5),
        throwsArgumentError,
      );
    });
  });

  group('toMarkdown with a minimum for a single file', () {
    const c = FileCoverage('lib/c.dart', found: 10, hit: 4);
    const line = 'the minimum for a single file';

    test('has no line about single files without it', () {
      final markdown = checkCoverage([a, b], minimum: 0).toMarkdown();

      expect(markdown, isNot(contains('single file')));
    });

    test('says that no file is below it', () {
      final markdown = checkCoverage(
        [a, b],
        minimum: 70,
        fileMinimum: 50,
      ).toMarkdown();

      expect(markdown, contains('Passed: 75.0 % of 20 lines ran'));
      expect(
        markdown,
        contains('\n\nPassed: no file is below 50.0 %, $line.\n'),
      );
      expect(markdown, isNot(contains('Failed')));
    });

    test('keeps the verdict for the total and names one file', () {
      final markdown = checkCoverage(
        [a, b],
        minimum: 70,
        fileMinimum: 60,
      ).toMarkdown();

      expect(markdown, contains('Passed: 75.0 % of 20 lines ran'));
      expect(
        markdown,
        contains('\n\nFailed: 1 file is below 60.0 %, $line: the first row.\n'),
      );
      expect(markdown, contains('| `lib/b.dart` | 50.0 % | 5 |'));
    });

    test('counts several files, which are the first rows of the table', () {
      final markdown = checkCoverage(
        [a, b, c],
        minimum: 0,
        fileMinimum: 60,
      ).toMarkdown();

      expect(
        markdown,
        contains('Failed: 2 files are below 60.0 %, $line: the first 2 rows.'),
      );
      expect(
        markdown.indexOf('lib/c.dart'),
        lessThan(markdown.indexOf('lib/b.dart')),
      );
    });

    test('says how many are not shown when the table is cut', () {
      final files = [
        for (var i = 0; i < 5; i++)
          FileCoverage('lib/f$i.dart', found: 2, hit: 1),
      ];
      final result = checkCoverage(files, minimum: 0, fileMinimum: 60);

      expect(
        result.toMarkdown(maxFiles: 3),
        contains(
          'Failed: 5 files are below 60.0 %, $line: '
          'the 3 rows shown and 2 more.',
        ),
      );
      expect(
        result.toMarkdown(maxFiles: 5),
        contains('$line: the first 5 rows.'),
      );
    });

    test('both verdicts can fail', () {
      final markdown = checkCoverage(
        [a, b],
        minimum: 80,
        fileMinimum: 60,
      ).toMarkdown();

      expect(markdown, contains('Failed: 75.0 % of 20 lines ran'));
      expect(markdown, contains('Failed: 1 file is below 60.0 %'));
    });
  });

  group('toMarkdown', () {
    test('states the verdict and lists files with lines that never ran', () {
      final markdown = checkCoverage(
        [a, b, generated],
        minimum: 70,
        exclude: [Glob('**/*.g.dart')],
      ).toMarkdown();

      expect(
        markdown,
        contains(
          'Passed: 75.0 % of 20 lines ran (minimum 70.0 %). '
          '2 files counted, 1 excluded.',
        ),
      );
      expect(markdown, contains('| `lib/b.dart` | 50.0 % | 5 |'));
      expect(markdown, isNot(contains('lib/a.dart')));
    });

    test('has no table when every line ran', () {
      final markdown = checkCoverage([a], minimum: 100).toMarkdown();

      expect(markdown, isNot(contains('| File |')));
    });

    test('cuts a long table', () {
      final files = [
        for (var i = 0; i < 5; i++)
          FileCoverage('lib/f$i.dart', found: 2, hit: 1),
      ];
      final markdown = checkCoverage(files, minimum: 0).toMarkdown(maxFiles: 3);

      expect(markdown, contains('lib/f2.dart'));
      expect(markdown, isNot(contains('lib/f3.dart')));
      expect(markdown, contains('| ... 2 more | | |'));
    });
  });

  group('unreportedFiles', () {
    test('names the source files the report does not have, sorted', () {
      expect(
        unreportedFiles(
          ['lib/z.dart', 'lib/a.dart', 'lib/src/new.dart', 'lib/b.dart'],
          [a, b],
        ),
        ['lib/src/new.dart', 'lib/z.dart'],
      );
    });

    test('is empty when the report has every file', () {
      expect(unreportedFiles(['lib/a.dart', 'lib/b.dart'], [a, b]), isEmpty);
      expect(unreportedFiles(<String>[], [a, b]), isEmpty);
    });

    test('names every file for an empty report', () {
      expect(unreportedFiles(['lib/a.dart'], []), ['lib/a.dart']);
    });

    test('leaves out excluded files', () {
      expect(
        unreportedFiles(
          ['lib/new.dart', 'lib/new.g.dart'],
          [a],
          exclude: [Glob('**/*.g.dart')],
        ),
        ['lib/new.dart'],
      );
    });

    test('finds a file of a report written inside a directory', () {
      // The report of example/ says lib/a.dart.
      expect(
        unreportedFiles(['example/lib/a.dart', 'example/lib/c.dart'], [a]),
        ['example/lib/c.dart'],
      );
    });

    test('finds a file the report names with its whole path', () {
      const whole = FileCoverage(
        '/home/runner/work/app/lib/a.dart',
        found: 1,
        hit: 1,
      );

      expect(unreportedFiles(['lib/a.dart', 'lib/c.dart'], [whole]), [
        'lib/c.dart',
      ]);
    });

    test('compares whole names, not the ends of names', () {
      // mylib/a.dart is not lib/a.dart, and src/a.dart is not a.dart of lib.
      const myLib = FileCoverage('mylib/a.dart', found: 1, hit: 1);
      const inSrc = FileCoverage('lib/src/a.dart', found: 1, hit: 1);

      expect(unreportedFiles(['lib/a.dart'], [myLib]), ['lib/a.dart']);
      expect(unreportedFiles(['mylib/a.dart'], [a]), ['mylib/a.dart']);
      expect(unreportedFiles(['lib/a.dart'], [inSrc]), ['lib/a.dart']);
    });

    test('reads ./ and backslashes like the report does', () {
      const windows = FileCoverage(r'lib\src\w.dart', found: 1, hit: 1);

      expect(
        unreportedFiles(
          ['./lib/a.dart', r'lib\src\w.dart', r'.\lib\c.dart'],
          [a, windows],
        ),
        ['lib/c.dart'],
      );
    });

    test('names a file once', () {
      expect(unreportedFiles(['lib/c.dart', './lib/c.dart'], [a]), [
        'lib/c.dart',
      ]);
    });
  });

  group('unreportedFiles, a pattern written for the report', () {
    // The report of example/ says lib/a.dart; the sources are given from
    // the directory above it.
    const sources = [
      'example/lib/a.dart',
      'example/lib/gen/api.dart',
      'example/lib/src/screen.dart',
    ];

    test('leaves out a file by the path the report would have', () {
      expect(unreportedFiles(sources, [a], exclude: [Glob('lib/gen/**')]), [
        'example/lib/src/screen.dart',
      ]);
    });

    test('still leaves out a file by the path as it was given', () {
      expect(
        unreportedFiles(sources, [a], exclude: [Glob('example/lib/gen/**')]),
        ['example/lib/src/screen.dart'],
      );
    });

    test('the file is listed without a pattern for it', () {
      expect(unreportedFiles(sources, [a], exclude: [Glob('lib/other/**')]), [
        'example/lib/gen/api.dart',
        'example/lib/src/screen.dart',
      ]);
    });

    test('works for a report with whole paths', () {
      const whole = FileCoverage(
        '/home/runner/work/app/lib/a.dart',
        found: 1,
        hit: 1,
      );

      expect(
        unreportedFiles(
          ['lib/a.dart', 'lib/gen/api.dart', 'lib/c.dart'],
          [whole],
          exclude: [Glob('/home/runner/work/app/lib/gen/**')],
        ),
        ['lib/c.dart'],
      );
    });

    test('a report without any of the source files teaches nothing', () {
      const other = FileCoverage('lib/other.dart', found: 1, hit: 1);

      expect(
        unreportedFiles(
          ['example/lib/gen/api.dart'],
          [other],
          exclude: [Glob('lib/gen/**')],
        ),
        ['example/lib/gen/api.dart'],
      );
    });

    test('the start of the path is replaced, not cut anywhere', () {
      // The report would say lib/lib/gen/api.dart, which the pattern does
      // not match. Trying every end of the path would leave the file out.
      expect(
        unreportedFiles(
          ['example/lib/a.dart', 'example/lib/lib/gen/api.dart'],
          [a],
          exclude: [Glob('lib/gen/**')],
        ),
        ['example/lib/lib/gen/api.dart'],
      );
    });

    test('a file of another directory keeps its path', () {
      // Nothing was learnt about toolbox/: the report has no file of it.
      // The name is as long as example/ on purpose.
      expect(
        unreportedFiles(
          ['example/lib/a.dart', 'toolbox/lib/gen/api.dart'],
          [a],
          exclude: [Glob('lib/gen/**')],
        ),
        ['toolbox/lib/gen/api.dart'],
      );
    });

    test('reads ./ and backslashes first', () {
      expect(
        unreportedFiles(
          [r'.\example\lib\a.dart', r'.\example\lib\gen\api.dart'],
          [a],
          exclude: [Glob('lib/gen/**')],
        ),
        isEmpty,
      );
    });

    test('checkCoverage passes it on: not listed, the gate passes', () {
      final result = checkCoverage(
        [a],
        minimum: 0,
        exclude: [Glob('lib/gen/**')],
        sourceFiles: ['example/lib/a.dart', 'example/lib/gen/api.dart'],
        failUnreported: true,
      );

      expect(result.unreported, isEmpty);
      expect(result.passed, isTrue);
    });
  });

  group('source files', () {
    CoverageResult check(List<String>? sourceFiles, {double minimum = 0}) {
      return checkCoverage(
        [a, b, generated],
        minimum: minimum,
        exclude: [Glob('**/*.g.dart')],
        sourceFiles: sourceFiles,
        sources: ['lib'],
      );
    }

    test('nothing is said without a list of source files', () {
      final result = check(null);

      expect(result.unreported, isNull);
      expect(result.toMarkdown(), isNot(contains('report')));
    });

    test('the report says that every file is there', () {
      final result = check(['lib/a.dart', 'lib/b.dart', 'lib/b.g.dart']);

      expect(result.unreported, isEmpty);
      expect(
        result.toMarkdown(),
        endsWith('\nEvery file of `lib` is in the report.\n'),
      );
    });

    test('the report lists one file after the table', () {
      final result = check(['lib/a.dart', 'lib/c.dart', 'lib/c.g.dart']);

      expect(result.unreported, ['lib/c.dart']);
      expect(
        result.toMarkdown(),
        endsWith(
          '| `lib/b.dart` | 50.0 % | 5 |\n'
          '\n'
          'Not in the report: 1 file of `lib`. No test loaded it, or '
          'nothing in it can run. It is not part of the numbers above.\n'
          '\n'
          '- `lib/c.dart`\n',
        ),
      );
    });

    test('the report lists several files, sorted', () {
      final result = check(['lib/d.dart', 'lib/c.dart']);

      expect(
        result.toMarkdown(),
        endsWith(
          'Not in the report: 2 files of `lib`. No test loaded them, or '
          'nothing in them can run. They are not part of the numbers above.\n'
          '\n'
          '- `lib/c.dart`\n'
          '- `lib/d.dart`\n',
        ),
      );
    });

    test('a file that is not in the report does not fail the gate', () {
      final result = check(['lib/c.dart'], minimum: 75);

      expect(result.unreported, hasLength(1));
      expect(result.passed, isTrue);
      expect(result.percent, 75);
      expect(result.files, hasLength(2));
      expect(result.excluded, 1);
    });

    test('the list is cut like the table', () {
      final result = check([for (var i = 1; i <= 5; i++) 'lib/n$i.dart']);
      final markdown = result.toMarkdown(maxFiles: 3);

      expect(markdown, contains('Not in the report: 5 files of `lib`.'));
      expect(markdown, endsWith('- `lib/n3.dart`\n- ... 2 more\n'));
      expect(markdown, isNot(contains('n4.dart')));

      expect(result.toMarkdown(maxFiles: 5), endsWith('- `lib/n5.dart`\n'));
    });

    test('the report names every directory', () {
      String where(List<String> sources) => checkCoverage(
        [a],
        minimum: 0,
        sourceFiles: ['lib/a.dart'],
        sources: sources,
      ).toMarkdown();

      expect(where(['lib', 'bin']), contains('of `lib` and `bin` is'));
      expect(
        where(['lib', 'bin', 'tool']),
        contains('of `lib`, `bin` and `tool` is'),
      );
      expect(where([]), contains('Every file of the sources is'));
    });

    test('the lists cannot be changed', () {
      final result = check(['lib/c.dart']);

      expect(() => result.unreported!.add('x'), throwsUnsupportedError);
      expect(() => result.sources.add('x'), throwsUnsupportedError);
    });
  });

  group('files of only directives', () {
    CoverageResult check(
      List<String> sourceFiles, {
      List<String> onlyDirectives = const [],
      bool failUnreported = false,
      List<Glob>? exclude,
    }) {
      return checkCoverage(
        [a, b, generated],
        minimum: 0,
        exclude: exclude ?? [Glob('**/*.g.dart')],
        sourceFiles: sourceFiles,
        onlyDirectives: onlyDirectives,
        sources: ['lib'],
        failUnreported: failUnreported,
      );
    }

    test('are counted, not listed', () {
      final result = check(
        ['lib/a.dart', 'lib/app.dart', 'lib/c.dart', 'lib/models.dart'],
        onlyDirectives: ['lib/models.dart', 'lib/app.dart'],
      );

      expect(result.unreported, ['lib/c.dart']);
      expect(result.onlyDirectives, ['lib/app.dart', 'lib/models.dart']);
    });

    test('are nobody\'s business when the report has them', () {
      // A file of directives that is in the report after all, for example
      // because the text was read wrongly, is an ordinary file.
      final result = check(
        ['lib/a.dart', 'lib/b.dart'],
        onlyDirectives: ['lib/a.dart'],
      );

      expect(result.unreported, isEmpty);
      expect(result.onlyDirectives, isEmpty);
    });

    test('are left out when excluded, like any other file', () {
      final result = check(
        ['lib/a.dart', 'lib/models.dart'],
        onlyDirectives: ['lib/models.dart'],
        exclude: [Glob('lib/models.dart')],
      );

      expect(result.unreported, isEmpty);
      expect(result.onlyDirectives, isEmpty);
    });

    test('are found with ./ and backslashes as well', () {
      final result = check(
        ['./lib/models.dart', r'lib\app.dart', 'lib/c.dart'],
        onlyDirectives: [r'lib\models.dart', './lib/app.dart'],
      );

      expect(result.unreported, ['lib/c.dart']);
      expect(result.onlyDirectives, ['lib/app.dart', 'lib/models.dart']);
    });

    test('a path that is no source file changes nothing', () {
      final result = check(['lib/a.dart'], onlyDirectives: ['lib/other.dart']);

      expect(result.unreported, isEmpty);
      expect(result.onlyDirectives, isEmpty);
    });

    test('there are none without a list of source files', () {
      final result = checkCoverage(
        [a],
        minimum: 0,
        onlyDirectives: ['lib/models.dart'],
      );

      expect(result.unreported, isNull);
      expect(result.onlyDirectives, isEmpty);
      expect(result.toMarkdown(), isNot(contains('directives')));
    });

    test('a result made by hand sorts them too', () {
      final result = CoverageResult(
        minimum: 0,
        files: const [],
        excluded: 0,
        unreported: const [],
        onlyDirectives: const ['lib/b.dart', 'lib/a.dart'],
      );

      expect(result.onlyDirectives, ['lib/a.dart', 'lib/b.dart']);
    });

    test('the list cannot be changed', () {
      final result = check(
        ['lib/models.dart'],
        onlyDirectives: ['lib/models.dart'],
      );

      expect(() => result.onlyDirectives.add('x'), throwsUnsupportedError);
    });

    test('the report names one after "every file"', () {
      final result = check(
        ['lib/a.dart', 'lib/models.dart'],
        onlyDirectives: ['lib/models.dart'],
      );

      expect(
        result.toMarkdown(),
        endsWith(
          '\nEvery file of `lib` is in the report, apart from 1 file that '
          'has only directives (`import`, `export`, `part`, `library`): '
          'nothing in it can run.\n',
        ),
      );
    });

    test('the report counts several', () {
      final result = check(
        ['lib/a.dart', 'lib/app.dart', 'lib/models.dart'],
        onlyDirectives: ['lib/app.dart', 'lib/models.dart'],
      );

      expect(
        result.toMarkdown(),
        contains(
          'apart from 2 files that have only directives (`import`, '
          '`export`, `part`, `library`): nothing in them can run.\n',
        ),
      );
    });

    test('the report names them after the list of the other files', () {
      final result = check(
        ['lib/c.dart', 'lib/models.dart'],
        onlyDirectives: ['lib/models.dart'],
      );

      expect(
        result.toMarkdown(),
        endsWith(
          '\nNot in the report: 1 file of `lib`. No test loaded it, or '
          'nothing in it can run. It is not part of the numbers above.\n'
          '\n'
          '- `lib/c.dart`\n'
          '\n'
          'Not listed: 1 file that has only directives (`import`, `export`, '
          '`part`, `library`): nothing in it can run.\n',
        ),
      );
      expect(result.toMarkdown(), isNot(contains('models.dart')));
    });

    test('the report comes after a list that was cut', () {
      final result = check(
        [for (var i = 10; i < 22; i++) 'lib/x$i.dart', 'lib/models.dart'],
        onlyDirectives: ['lib/models.dart'],
      );

      expect(
        result.toMarkdown(),
        endsWith(
          '- ... 2 more\n\nNot listed: 1 file that has only '
          'directives (`import`, `export`, `part`, `library`): nothing in '
          'it can run.\n',
        ),
      );
    });
  });

  group('failUnreported', () {
    CoverageResult check(
      List<String> sourceFiles, {
      List<String> onlyDirectives = const [],
      bool failUnreported = true,
      double minimum = 0,
    }) {
      return checkCoverage(
        [a, b],
        minimum: minimum,
        sourceFiles: sourceFiles,
        onlyDirectives: onlyDirectives,
        sources: ['lib'],
        failUnreported: failUnreported,
      );
    }

    test('a file that is not in the report fails the gate', () {
      final result = check(['lib/a.dart', 'lib/c.dart']);

      expect(result.allReported, isFalse);
      expect(result.totalPassed, isTrue);
      expect(result.passed, isFalse);
    });

    test('the same file does not fail it without the switch', () {
      final result = check(['lib/a.dart', 'lib/c.dart'], failUnreported: false);

      expect(result.allReported, isFalse);
      expect(result.passed, isTrue);
    });

    test('the gate passes when every file is in the report', () {
      final result = check(['lib/a.dart', 'lib/b.dart']);

      expect(result.allReported, isTrue);
      expect(result.passed, isTrue);
    });

    test('a file of only directives does not fail the gate', () {
      final result = check(
        ['lib/a.dart', 'lib/models.dart'],
        onlyDirectives: ['lib/models.dart'],
      );

      expect(result.passed, isTrue);
    });

    test('does not rescue a total that is too low', () {
      final result = check(['lib/a.dart', 'lib/b.dart'], minimum: 90);

      expect(result.allReported, isTrue);
      expect(result.passed, isFalse);
    });

    test('needs the list of source files', () {
      expect(
        () => checkCoverage([a], minimum: 0, failUnreported: true),
        throwsA(
          isA<ArgumentError>().having((e) => e.name, 'name', 'failUnreported'),
        ),
      );
    });

    test('everything is reported when nobody asked', () {
      expect(checkCoverage([a], minimum: 0).allReported, isTrue);
    });

    test('the report gives a verdict when it passes', () {
      expect(
        check(['lib/a.dart']).toMarkdown(),
        endsWith('\nPassed: every file of `lib` is in the report.\n'),
      );
      expect(
        check(
          ['lib/a.dart', 'lib/models.dart'],
          onlyDirectives: ['lib/models.dart'],
        ).toMarkdown(),
        contains(
          '\nPassed: every file of `lib` is in the report, apart from 1 ',
        ),
      );
    });

    test('the report gives a verdict when it fails', () {
      expect(
        check(['lib/c.dart', 'lib/d.dart']).toMarkdown(),
        contains(
          '\nFailed, not in the report: 2 files of `lib`. No test loaded '
          'them, or nothing in them can run. They are not part of the '
          'numbers above.\n\n- `lib/c.dart`\n- `lib/d.dart`\n',
        ),
      );
    });

    test('the report has no verdict without the switch', () {
      final passed = check(['lib/a.dart'], failUnreported: false);
      final missing = check(['lib/c.dart'], failUnreported: false);

      expect(passed.toMarkdown(), contains('\nEvery file of `lib` is'));
      expect(missing.toMarkdown(), contains('\nNot in the report: 1 file'));
    });
  });
}
