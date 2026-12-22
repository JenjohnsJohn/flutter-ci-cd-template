import 'dart:io';

import 'package:ci_tools/defines.dart';

const _usage = '''
Fails when the files for --dart-define-from-file, one per flavour, do not
have the same keys with the same kind of value.

Usage: dart run bin/check_defines.dart [--optional <key>]... <file> [<file>...]

  --optional <key>   A key that may be missing from some of the files.
                     May be given several times.
  file               A JSON file with the defines of one flavour.

Exit codes: 0 the files agree, 1 they do not, 2 wrong arguments or a file that is not a JSON object.''';

Future<void> main(List<String> arguments) async {
  final optional = <String>{};
  final paths = <String>[];

  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    if (argument == '--help' || argument == '-h') {
      stdout.writeln(_usage);
      return;
    }
    if (argument == '--optional') {
      if (i + 1 >= arguments.length) _fail('$argument needs a value');
      optional.add(arguments[++i]);
    } else if (argument.startsWith('-')) {
      _fail('unknown option $argument');
    } else if (paths.contains(argument)) {
      _fail('$argument is given twice');
    } else {
      paths.add(argument);
    }
  }
  if (paths.isEmpty) _fail('at least one file is needed');

  final files = <DefineFile>[];
  for (final path in paths) {
    final file = File(path);
    if (!file.existsSync()) _fail('$path does not exist');
    try {
      files.add(parseDefineFile(file.readAsStringSync(), path: path));
    } on FileSystemException catch (error) {
      _fail('$path: ${error.message}');
    } on FormatException catch (error) {
      _fail(error.message);
    }
  }

  final result = checkDefineFiles(files, optional: optional);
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
    ..writeln('check_defines: $message')
    ..writeln()
    ..writeln(_usage);
  exit(2);
}
