import 'dart:io';

import 'package:ci_tools/defines.dart';

const _usage = '''
Fails when the files for --dart-define-from-file, one per flavour, do not
have the same keys with the same kind of value.

With --source it also fails when the code asks for a key that no file has,
or reads a key as a number or as true/false that a file has as something else.

Usage: dart run bin/check_defines.dart [--optional <key>]... [--source <path>]... <file> [<file>...]

  --optional <key>   A key that may be missing from some of the files, or
                     from all of them. May be given several times.
  --source <path>    A directory of Dart code, usually lib, or one Dart file.
                     Its calls of String.fromEnvironment, int.fromEnvironment,
                     bool.fromEnvironment and bool.hasEnvironment are compared
                     with the files. May be given several times.
  file               The defines of one flavour, as a JSON file or as a .env
                     file with one KEY=value per line.

Exit codes: 0 everything agrees, 1 it does not, 2 wrong arguments, a file that cannot be read or a source path that does not exist.''';

Future<void> main(List<String> arguments) async {
  final optional = <String>{};
  final paths = <String>[];
  final sources = <String>[];

  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    if (argument == '--help' || argument == '-h') {
      stdout.writeln(_usage);
      return;
    }
    if (argument == '--optional') {
      if (i + 1 >= arguments.length) _fail('$argument needs a value');
      optional.add(arguments[++i]);
    } else if (argument == '--source') {
      if (i + 1 >= arguments.length) _fail('$argument needs a value');
      sources.add(arguments[++i]);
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
      files.add(readDefineFile(file.readAsStringSync(), path: path));
    } on FileSystemException catch (error) {
      _fail('$path: ${error.message}');
    } on FormatException catch (error) {
      _fail(error.message);
    }
  }

  final result = checkDefineFiles(files, optional: optional);
  var markdown = result.toMarkdown();
  var passed = result.passed;

  if (sources.isNotEmpty) {
    final reads = <DefineRead>[];
    for (final path in _dartFiles(sources)) {
      try {
        reads.addAll(
          findDefineReads(File(path).readAsStringSync(), path: path),
        );
      } on FileSystemException catch (error) {
        _fail('$path: ${error.message}');
      }
    }
    final inCode = checkDefineReads(files, reads, optional: optional);
    markdown = '$markdown\n${inCode.toMarkdown()}';
    passed = passed && inCode.passed;
  }
  stdout.write(markdown);

  // On GitHub Actions the same text goes to the summary page of the run.
  final summary = Platform.environment['GITHUB_STEP_SUMMARY'];
  if (summary != null && summary.isNotEmpty) {
    File(summary).writeAsStringSync(markdown, mode: FileMode.append);
  }

  // Not exit(): the output above has to be flushed first.
  exitCode = passed ? 0 : 1;
}

/// The Dart files of [sources], each a directory or a file, sorted within a
/// directory. Directories whose name starts with a dot are left out.
List<String> _dartFiles(List<String> sources) {
  final found = <String>[];
  for (final source in sources) {
    if (FileSystemEntity.isFileSync(source)) {
      found.add(source);
      continue;
    }
    final directory = Directory(source);
    if (!directory.existsSync()) _fail('$source does not exist');
    final root = source.endsWith('/')
        ? source.substring(0, source.length - 1)
        : source;
    final inside = <String>[];
    for (final entity in directory.listSync(recursive: true)) {
      if (entity is! File) continue;
      final relative = entity.path
          .substring(directory.path.length)
          .replaceAll(r'\', '/')
          .replaceFirst(RegExp('^/+'), '');
      if (!relative.endsWith('.dart')) continue;
      if (relative.split('/').any((part) => part.startsWith('.'))) continue;
      inside.add('$root/$relative');
    }
    found.addAll(inside..sort());
  }
  return found;
}

Never _fail(String message) {
  stderr
    ..writeln('check_defines: $message')
    ..writeln()
    ..writeln(_usage);
  exit(2);
}
