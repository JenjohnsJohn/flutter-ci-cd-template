import 'dart:io';

import 'package:ci_tools/release.dart';

const _usage = '''
Fails when a release tag, the pubspec version and the changelog disagree.
Prints the changelog section of the release, to be used as release notes.

Usage: dart run bin/check_release.dart [--tag <tag>] [--pubspec <file>]
                                       [--changelog <file>] [--notes <file>]

  --tag <tag>          The tag being released, for example v1.4.0.
                       Default: the GITHUB_REF_NAME environment variable.
  --pubspec <file>     Default: pubspec.yaml
  --changelog <file>   Default: CHANGELOG.md
  --notes <file>       Also write the release notes to this file.

Exit codes: 0 consistent, 1 something disagrees, 2 wrong arguments or an unreadable file.''';

const _options = {'--tag', '--pubspec', '--changelog', '--notes'};

Future<void> main(List<String> arguments) async {
  final values = <String, String>{};

  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    if (argument == '--help' || argument == '-h') {
      stdout.writeln(_usage);
      return;
    }
    if (!_options.contains(argument)) _fail('unknown argument $argument');
    if (i + 1 >= arguments.length) _fail('$argument needs a value');
    values[argument] = arguments[++i];
  }

  final tag = values['--tag'] ?? Platform.environment['GITHUB_REF_NAME'] ?? '';
  if (tag.isEmpty) _fail('--tag is required outside GitHub Actions');

  final result = checkRelease(
    tag: tag,
    pubspec: _read(values['--pubspec'] ?? 'pubspec.yaml'),
    changelog: _read(values['--changelog'] ?? 'CHANGELOG.md'),
  );

  if (!result.passed) {
    stderr.writeln('check_release: $tag cannot be released yet.');
    for (final problem in result.problems) {
      stderr.writeln('- $problem');
    }
    exitCode = 1;
    return;
  }

  final notes = '${result.notes}\n';
  stdout.write(notes);
  final notesPath = values['--notes'];
  if (notesPath != null) File(notesPath).writeAsStringSync(notes);
}

String _read(String path) {
  final file = File(path);
  if (!file.existsSync()) _fail('$path does not exist');
  try {
    return file.readAsStringSync();
  } on FileSystemException catch (error) {
    _fail('$path: ${error.message}');
  }
}

Never _fail(String message) {
  stderr
    ..writeln('check_release: $message')
    ..writeln()
    ..writeln(_usage);
  exit(2);
}
