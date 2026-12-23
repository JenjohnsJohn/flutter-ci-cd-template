import 'define_files.dart';

/// Reads [contents], the text of a define file, as JSON or as a `.env` file.
///
/// The Flutter tool decides by the text and not by the name of the file:
/// text that starts with `{` is JSON, everything else is read line by line
/// as `KEY=value`. This function does the same, with one difference: a file
/// whose name ends in `.json` is always read as JSON, so that a JSON file
/// with a mistake in it gets a message about JSON.
///
/// Throws a [FormatException] when the text cannot be read.
DefineFile readDefineFile(String contents, {required String path}) {
  final json =
      contents.trimLeft().startsWith('{') ||
      path.toLowerCase().endsWith('.json');
  return json
      ? parseDefineFile(contents, path: path)
      : parseEnvDefineFile(contents, path: path);
}

/// Reads [contents], the text of a `.env` file for `--dart-define-from-file`,
/// by the rules of the Flutter tool:
///
/// - One `KEY=value` per line. Empty lines and lines that start with `#` do
///   not count, and neither does space around a line, the `=` or the value.
/// - A key is made of letters, digits and `_` and does not start with a
///   digit.
/// - A value can stand in double quotes, single quotes or backquotes. The
///   quotes are taken off and nothing inside them is changed: `\n` stays a
///   backslash and an `n`.
/// - After a value in quotes, and after a value without quotes that has no
///   space in it, a `#` starts a comment.
/// - A value without quotes that has a space in it is kept whole, to the
///   end of the line.
///
/// Every define reaches the app as text, so the kind of a value is a matter
/// of how it is written, as in a JSON file. A value without quotes that is
/// a whole number or `true`/`false` counts as that ([DefineType.number],
/// [DefineType.boolean]). A value in quotes is text, and so is everything
/// else.
///
/// Two things are problems of the file ([DefineFile.problems]): a key that
/// is there twice (the Flutter tool takes the later line and says nothing),
/// and a value without quotes that has both a space and a `#` (the comment
/// becomes part of the value).
///
/// Throws a [FormatException] for a line that is not `KEY=value` and for a
/// value that starts with `"""`: the Flutter tool stops the build for both.
/// The message names the line by its number and never repeats its text.
DefineFile parseEnvDefineFile(String contents, {required String path}) {
  final types = <String, DefineType>{};
  final textAlsoReadableAs = <String, DefineType>{};
  final problems = <String>[];
  final firstLine = <String, int>{};

  for (final (:key, :value, :line) in _entries(contents, path)) {
    final earlier = firstLine[key];
    if (earlier != null) {
      problems.add(
        '"$key" is in $path twice, in lines $earlier and $line. '
        'The later line wins.',
      );
    } else {
      firstLine[key] = line;
    }

    if (!value.quoted && value.text.contains('#')) {
      problems.add(
        '"$key" in $path, line $line, has a value with a space and a # '
        'and no quotes. Flutter keeps the rest of the line, the comment '
        'included. Put the value in quotes.',
      );
    }

    // The later line wins, as in the Flutter tool.
    textAlsoReadableAs.remove(key);
    final readable = switch (value.text) {
      'true' || 'false' => DefineType.boolean,
      final text when int.tryParse(text) != null => DefineType.number,
      _ => null,
    };
    if (value.quoted || readable == null) {
      types[key] = DefineType.text;
      if (readable != null) textAlsoReadableAs[key] = readable;
    } else {
      types[key] = readable;
    }
  }

  return DefineFile(
    path: path,
    types: types,
    problems: problems,
    textAlsoReadableAs: textAlsoReadableAs,
  );
}

typedef _Value = ({String text, bool quoted});

/// The lines of [contents] that set a key, in the order of the file.
Iterable<({String key, _Value value, int line})> _entries(
  String contents,
  String path,
) sync* {
  final lines = contents.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final line = lines[i].trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final number = i + 1;

    final match = _keyAndRest.firstMatch(line);
    if (match == null) {
      throw FormatException(
        '$path, line $number is not KEY=value. A key is made of letters, '
        'digits and _ and does not start with a digit.',
      );
    }
    final key = match.group(1)!;
    final rest = match.group(2)!;
    if (rest.startsWith('"""')) {
      throw FormatException(
        '$path, line $number: the value of "$key" starts with """. '
        'Flutter does not read values that go over several lines.',
      );
    }
    yield (key: key, value: _valueOf(rest), line: number);
  }
}

/// A key, the `=` and what follows it. The line was trimmed before.
final _keyAndRest = RegExp(r'^([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$');

/// What may follow a value: space, and a comment or nothing.
final _spaceThenComment = RegExp(r'^\s*(#.*)?$');

_Value _valueOf(String rest) {
  for (final quote in const ['"', "'", '`']) {
    if (!rest.startsWith(quote)) continue;
    // The closing quote is the last one that has nothing but a comment
    // after it, so a quote inside the value does not end it.
    for (
      var end = rest.lastIndexOf(quote);
      end > 0;
      end = rest.lastIndexOf(quote, end - 1)
    ) {
      if (_spaceThenComment.hasMatch(rest.substring(end + 1))) {
        return (text: rest.substring(1, end), quoted: true);
      }
    }
  }

  // Without quotes: up to the first space or #, when only a comment follows.
  final stop = rest.indexOf(_stopsBareValue);
  if (stop < 0) return (text: rest, quoted: false);
  if (_spaceThenComment.hasMatch(rest.substring(stop))) {
    return (text: rest.substring(0, stop), quoted: false);
  }
  // Something else follows the space: the whole rest of the line.
  return (text: rest, quoted: false);
}

final _stopsBareValue = RegExp(r'[#\s]');
