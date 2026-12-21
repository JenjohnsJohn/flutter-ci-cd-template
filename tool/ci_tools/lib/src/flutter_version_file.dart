/// The one file that holds the Flutter version a project pins.
library;

import 'dart:io';

/// Where the pinned version lives when nothing else is said.
const defaultFlutterVersionFile = '.flutter-version';

final _version = RegExp(
  r'^(\d+)\.(\d+)\.(\d+)(-[0-9A-Za-z.-]+)?(\+[0-9A-Za-z.-]+)?$',
);

/// The version in [contents], the text of a version file: one line such as
/// `3.50.3`. Space and line ends around it are ignored.
///
/// [path] is only used to name the file in the message of an error.
///
/// Throws a [FormatException] that says what to write when the text is
/// empty, has more than one line, starts with a `v` or is not a version.
String parseFlutterVersionFile(
  String contents, {
  String path = defaultFlutterVersionFile,
}) {
  final text = contents.trim();
  if (text.isEmpty) {
    throw FormatException(
      '$path is empty. Write one line with the Flutter version, '
      'for example 3.50.3',
    );
  }
  if (text.contains('\n') || text.contains('\r')) {
    throw FormatException(
      '$path has more than one line. Keep one line with the Flutter '
      'version, for example 3.50.3',
    );
  }
  if (text.startsWith(RegExp('[vV]')) && _version.hasMatch(text.substring(1))) {
    throw FormatException(
      '$path says "$text". Write the version without the v: '
      '${text.substring(1)}',
    );
  }
  if (!_version.hasMatch(text)) {
    throw FormatException(
      '$path says "$text", which is not a Flutter version such as 3.50.3',
    );
  }
  return text;
}

/// Reads the pinned Flutter version from the file at [path].
///
/// Throws a [FormatException] when the file does not exist, cannot be read
/// or does not hold one version (see [parseFlutterVersionFile]).
String readFlutterVersionFile([String path = defaultFlutterVersionFile]) {
  final file = File(path);
  if (!file.existsSync()) {
    throw FormatException(
      '$path does not exist. Create it with one line, the Flutter version, '
      'for example 3.50.3',
    );
  }
  final String contents;
  try {
    contents = file.readAsStringSync();
  } on FileSystemException catch (error) {
    throw FormatException('$path: ${error.message}');
  }
  return parseFlutterVersionFile(contents, path: path);
}
