import 'dart:io';

import 'package:ci_tools/coverage.dart';

const _usage = '''
Fails when the line coverage of an lcov report is below a minimum.

Usage: dart run bin/check_coverage.dart [--min <percent>] [--min-file <percent>]
                                        [--exclude <glob>]... [--source <dir>]...
                                        [--fail-unreported] [report]

At least one of --min, --min-file and --source is needed.

  --min <percent>       Lowest line coverage of all files together that
                        passes, 0 to 100. Without it, the total is shown
                        and not judged.
  --min-file <percent>  Lowest line coverage a single file may have, 0 to
                        100. Without it, files are not judged one by one.
  --exclude <glob>      Files that do not count, for example "**/*.g.dart".
                        May be given several times.
  --source <dir>        A directory with the code that should be tested, for
                        example "lib". Its Dart files that are not in the
                        report are listed; they do not fail the check.
                        A file of only imports, exports and parts is not
                        listed. May be given several times.
  --fail-unreported     A listed file fails the check. Needs --source.
  report                Path of the report. Default: coverage/lcov.info

Exit codes: 0 passed, 1 below the minimum or a file not in the report with
--fail-unreported, 2 wrong arguments or unreadable report.''';

Future<void> main(List<String> arguments) async {
  double? minimum;
  double? fileMinimum;
  final exclude = <Glob>[];
  final sources = <String>[];
  var failUnreported = false;
  String? reportPath;

  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    if (argument == '--help' || argument == '-h') {
      stdout.writeln(_usage);
      return;
    }
    if (argument == '--fail-unreported') {
      failUnreported = true;
      continue;
    }
    if (argument == '--min' ||
        argument == '--min-file' ||
        argument == '--exclude' ||
        argument == '--source') {
      if (i + 1 >= arguments.length) _fail('$argument needs a value');
      final value = arguments[++i];
      if (argument == '--exclude') {
        exclude.add(Glob(value));
      } else if (argument == '--source') {
        sources.add(_directoryName(value));
      } else {
        final percent = double.tryParse(value);
        if (percent == null || !(percent >= 0 && percent <= 100)) {
          _fail('$argument must be a number between 0 and 100, got "$value"');
        }
        if (argument == '--min') {
          minimum = percent;
        } else {
          fileMinimum = percent;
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
  if (minimum == null && fileMinimum == null && sources.isEmpty) {
    _fail('nothing to check: give --min, --min-file or --source');
  }
  if (failUnreported && sources.isEmpty) {
    _fail('--fail-unreported needs --source');
  }

  final report = File(reportPath ?? 'coverage/lcov.info');
  if (!report.existsSync()) {
    _fail('${report.path} does not exist - run the tests with --coverage');
  }

  final sourceFiles = sources.isEmpty ? null : _dartFiles(sources);

  final CoverageResult result;
  try {
    result = checkCoverage(
      parseLcov(report.readAsStringSync()),
      minimum: minimum,
      fileMinimum: fileMinimum,
      exclude: exclude,
      sourceFiles: sourceFiles,
      onlyDirectives: [
        for (final path in sourceFiles ?? const <String>[])
          if (_hasOnlyDirectives(path)) path,
      ],
      sources: sources,
      failUnreported: failUnreported,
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

/// [value] with forward slashes and without `./` in front or a slash at the
/// end, so the report names the directory the way the paths in it start.
String _directoryName(String value) {
  var name = value.replaceAll(r'\', '/');
  while (name.startsWith('./')) {
    name = name.substring(2);
  }
  while (name.length > 1 && name.endsWith('/')) {
    name = name.substring(0, name.length - 1);
  }
  return name.isEmpty ? '.' : name;
}

/// The Dart files below the directories [sources]. Directories whose name
/// starts with a dot are left out.
List<String> _dartFiles(List<String> sources) {
  final found = <String>[];
  for (final source in sources) {
    final directory = Directory(source);
    if (!directory.existsSync()) {
      _fail('--source: $source is not a directory');
    }
    for (final entity in directory.listSync(recursive: true)) {
      if (entity is! File) continue;
      final relative = entity.path
          .substring(directory.path.length)
          .replaceAll(r'\', '/')
          .replaceFirst(RegExp('^/+'), '');
      if (!relative.endsWith('.dart')) continue;
      if (relative.split('/').any((part) => part.startsWith('.'))) continue;
      found.add(source == '.' ? relative : '$source/$relative');
    }
  }
  return found;
}

/// Whether the file at [path] holds nothing but directives. A file that
/// cannot be read as text does not.
bool _hasOnlyDirectives(String path) {
  try {
    return hasOnlyDirectives(File(path).readAsStringSync());
  } on FileSystemException {
    return false;
  }
}

Never _fail(String message) {
  stderr
    ..writeln('check_coverage: $message')
    ..writeln()
    ..writeln(_usage);
  exit(2);
}
