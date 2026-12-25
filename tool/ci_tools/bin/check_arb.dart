import 'dart:io';

import 'package:ci_tools/arb.dart';

const _usage = '''
Fails when a translation (.arb file) does not have every message of the
template file, has a message the template does not have, uses a
placeholder the template message does not have, has a plural or a select
without the case "other", or says another locale in "@@locale" than its
name does.

Usage: dart run bin/check_arb.dart [--l10n-yaml <file>] [--template <name>] [--allow-untranslated] [--use-escaping] [<directory>]

  --l10n-yaml <file>     The options file of flutter gen-l10n. Its arb-dir,
                         template-arb-file and use-escaping are used where
                         the command line says nothing. arb-dir is read from
                         the directory of that file.
  --template <name>      The file the messages are written in first, by its
                         name inside the directory. Default: app_en.arb.
  --allow-untranslated   A message without a translation is listed and does
                         not fail the check.
  --use-escaping         Read single quotes as flutter gen-l10n does with its
                         use-escaping option: '{' is plain text.
  directory              Where the .arb files are. Default: lib/l10n.

Exit codes: 0 the translations agree with the template, 1 they do not, 2 wrong arguments, no template file or a file that cannot be read.''';

Future<void> main(List<String> arguments) async {
  String? templateName;
  var allowUntranslated = false;
  var useEscaping = false;
  String? directoryPath;
  String? optionsPath;

  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    if (argument == '--help' || argument == '-h') {
      stdout.writeln(_usage);
      return;
    }
    if (argument == '--template') {
      if (i + 1 >= arguments.length) _fail('$argument needs a value');
      templateName = arguments[++i];
    } else if (argument == '--l10n-yaml') {
      if (i + 1 >= arguments.length) _fail('$argument needs a value');
      if (optionsPath != null) _fail('only one --l10n-yaml can be given');
      optionsPath = arguments[++i];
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

  // The command line wins over l10n.yaml, and both over the defaults of
  // flutter gen-l10n.
  if (optionsPath != null) {
    final L10nOptions options;
    try {
      options = readL10nYaml(
        File(optionsPath).readAsStringSync(),
        path: optionsPath,
      );
    } on FileSystemException catch (error) {
      _fail('$optionsPath: ${error.message}');
    } on FormatException catch (error) {
      _fail(error.message);
    }
    final fromFile = templateName == null && options.templateArbFile != null;
    templateName ??= options.templateArbFile;
    if (fromFile && _isPath(templateName!)) {
      _fail(
        '$optionsPath: template-arb-file is the name of a file inside '
        'arb-dir, not a path',
      );
    }
    useEscaping = useEscaping || (options.useEscaping ?? false);
    // arb-dir counts from the directory of l10n.yaml, the root of the
    // project, and not from where the tool was started.
    directoryPath ??= _join(
      _directoryOf(optionsPath),
      options.arbDir ?? 'lib/l10n',
    );
  }
  directoryPath ??= 'lib/l10n';
  templateName ??= 'app_en.arb';
  if (_isPath(templateName)) {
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

bool _isPath(String name) => name.contains('/') || name.contains(r'\');

/// The directory of the file at [path], or an empty text for a file of the
/// current directory.
String _directoryOf(String path) {
  final normal = path.replaceAll(r'\', '/');
  final slash = normal.lastIndexOf('/');
  return slash < 0 ? '' : normal.substring(0, slash == 0 ? 1 : slash);
}

/// [path] inside [directory]. A [path] that starts at the root stays as it
/// is.
String _join(String directory, String path) {
  if (directory.isEmpty || path.startsWith('/')) return path;
  return directory.endsWith('/') ? '$directory$path' : '$directory/$path';
}

Never _fail(String message) {
  stderr
    ..writeln('check_arb: $message')
    ..writeln()
    ..writeln(_usage);
  exit(2);
}
