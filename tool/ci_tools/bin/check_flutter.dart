import 'dart:io';

import 'package:ci_tools/flutter.dart';

const _usage = '''
Says whether a pinned Flutter version is still the newest stable release.

Usage: dart run bin/check_flutter.dart --pinned <version> [--report <file>]
                                       <releases.json>

  --pinned <version>   The Flutter version the project pins, for example 3.50.2.
  --report <file>      Also write the report (Markdown) to this file, for the
                       body of an issue.
  <releases.json>      Flutter's list of releases, downloaded beforehand from
                       https://storage.googleapis.com/flutter_infra_release/releases/releases_linux.json

Prints one line: the title for an issue when a newer stable is out.

Exit codes: 0 up to date, 1 a newer stable is out, 2 wrong arguments or an unreadable file.''';

const _options = {'--pinned', '--report'};

Future<void> main(List<String> arguments) async {
  final values = <String, String>{};
  final paths = <String>[];

  for (var i = 0; i < arguments.length; i++) {
    final argument = arguments[i];
    if (argument == '--help' || argument == '-h') {
      stdout.writeln(_usage);
      return;
    }
    if (!argument.startsWith('--')) {
      paths.add(argument);
      continue;
    }
    if (!_options.contains(argument)) _fail('unknown argument $argument');
    if (i + 1 >= arguments.length) _fail('$argument needs a value');
    values[argument] = arguments[++i];
  }

  final pinned = values['--pinned'];
  if (pinned == null) _fail('--pinned is required');
  if (paths.length != 1) _fail('expected one releases file');

  final file = File(paths.single);
  if (!file.existsSync()) _fail('${paths.single} does not exist');

  final FlutterCheck check;
  try {
    check = checkFlutter(pinned: pinned, releasesJson: file.readAsStringSync());
  } on FormatException catch (error) {
    _fail(error.message);
  } on FileSystemException catch (error) {
    _fail('${paths.single}: ${error.message}');
  }

  stdout.writeln(check.summary);
  final reportPath = values['--report'];
  if (reportPath != null) File(reportPath).writeAsStringSync(check.report);

  final summaryPath = Platform.environment['GITHUB_STEP_SUMMARY'];
  if (summaryPath != null && summaryPath.isNotEmpty) {
    File(summaryPath).writeAsStringSync(
      '### Flutter version\n\n${check.report}',
      mode: FileMode.append,
    );
  }

  if (!check.upToDate) exitCode = 1;
}

Never _fail(String message) {
  stderr
    ..writeln('check_flutter: $message')
    ..writeln()
    ..writeln(_usage);
  exit(2);
}
