import 'dart:io';

import 'package:ci_tools/arb.dart';

const _usage = '''
Fails when a translation (.arb file) does not have every message of the
template file, has a message the template does not have, uses a
placeholder the template message does not have, or has a plural or a select
without the case "other".

Usage: dart run bin/check_arb.dart [--template <name>] [--allow-untranslated] [--use-escaping] [<directory>]

  --template <name>      The file the messages are written in first, by its
                         name inside the directory. Default: app_en.arb.
  --allow-untranslated   A message without a translation is listed and does
                         not fail the check.
  --use-escaping         Read single quotes as flutter gen-l10n does with its
                         use-escaping option: '{' is plain text.
  directory              Where the .arb files are. Default: lib/l10n.

Exit codes: 0 the translations agree with the template, 1 they do not, 2 wrong arguments, no template file or a file that cannot be read.''';

Future<void> main(List<String> arguments) async {
  var templateName = 'app_en.arb';
  var allowUntranslated = false;
  var useEscaping = false;
  String? directoryPath;

  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    if (argument == '--help' || argument == '-h') {
      stdout.writeln(_usage);
      return;
    }
    if (argument == '--template') {
      if (i + 1 >= arguments.length) _fail('$argument needs a value');
      templateName = arguments[++i];
    } else if (argument == '--allow-untranslated') {
      allowUntranslated = true;
    } else if (argument == '--use-escaping') {
      useEscaping = true;
    } else if (argument.startsWith('-')) {
      _fail('unknown option $argument');
    } else if (directoryPath != null) {
      _fail('only one directory can be given');
    } else {
      directoryPath = argument;
    }
  }
  directoryPath ??= 'lib/l10n';
  if (templateName.contains('/') || templateName.contains(r'\')) {
    _fail('--template is the name of a file inside the directory, not a path');
  }

  final directory = Directory(directoryPath);
  if (!directory.existsSync()) _fail('$directoryPath does not exist');
  final root = directoryPath.endsWith('/')
      ? directoryPath.substring(0, directoryPath.length - 1)
      : directoryPath;
  final names = [
    for (final entity in directory.listSync())
      if (entity is File) entity.path.replaceAll(r'\', '/').split('/').last,
  ].where((name) => name.endsWith('.arb')).toList()..sort();
  if (!names.contains(templateName)) {
    _fail('$root has no $templateName. Name the template with --template');
  }

  ArbFile read(String name) {
    final path = '$root/$name';
    try {
      return parseArbFile(File(path).readAsStringSync(), path: path);
    } on FileSystemException catch (error) {
      _fail('$path: ${error.message}');
    } on FormatException catch (error) {
      _fail(error.message);
    }
  }

  final result = checkArbFiles(
    read(templateName),
    [
      for (final name in names)
        if (name != templateName) read(name),
    ],
    allowUntranslated: allowUntranslated,
    useEscaping: useEscaping,
  );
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
    ..writeln('check_arb: $message')
    ..writeln()
    ..writeln(_usage);
  exit(2);
}
