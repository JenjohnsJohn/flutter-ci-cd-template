import 'dart:io';

import 'package:ci_tools/coverage.dart';

const _usage = '''
Fails when the line coverage of an lcov report is below a minimum.

Usage: dart run bin/check_coverage.dart --min <percent> [--exclude <glob>]... [report]

  --min <percent>    Lowest line coverage that passes, 0 to 100.
  --exclude <glob>   Files that do not count, for example "**/*.g.dart".
                     May be given several times.
  report             Path of the report. Default: coverage/lcov.info

Exit codes: 0 passed, 1 below the minimum, 2 wrong arguments or unreadable report.''';

Future<void> main(List<String> arguments) async {
  double? minimum;
  final exclude = <Glob>[];
  String? reportPath;

  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    if (argument == '--help' || argument == '-h') {
      stdout.writeln(_usage);
      return;
    }
    if (argument == '--min' || argument == '--exclude') {
      if (i + 1 >= arguments.length) _fail('$argument needs a value');
      final value = arguments[++i];
      if (argument == '--exclude') {
        exclude.add(Glob(value));
      } else {
        minimum = double.tryParse(value);
        if (minimum == null || minimum < 0 || minimum > 100) {
          _fail('--min must be a number between 0 and 100, got "$value"');
        }
      }
    } else if (argument.startsWith('-')) {
      _fail('unknown option $argument');
    } else if (reportPath != null) {
      _fail('only one report can be checked');
    } else {
      reportPath = argument;
    }
  }
  if (minimum == null) _fail('--min is required');

  final report = File(reportPath ?? 'coverage/lcov.info');
  if (!report.existsSync()) {
    _fail('${report.path} does not exist - run the tests with --coverage');
  }

  final CoverageResult result;
  try {
    result = checkCoverage(
      parseLcov(report.readAsStringSync()),
      minimum: minimum,
      exclude: exclude,
    );
  } on FormatException catch (error) {
    _fail('${report.path}: ${error.message}');
  }

  final markdown = result.toMarkdown();
  stdout.write(markdown);

  // On GitHub Actions the same text goes to the summary page of the run.
  final summary = Platform.environment['GITHUB_STEP_SUMMARY'];
  if (summary != null && summary.isNotEmpty) {
    File(summary).writeAsStringSync(markdown, mode: FileMode.append);
  }

  // Not exit(): the output above has to be flushed first.
  exitCode = result.passed ? 0 : 1;
}

Never _fail(String message) {
  stderr
    ..writeln('check_coverage: $message')
    ..writeln()
    ..writeln(_usage);
  exit(2);
}
