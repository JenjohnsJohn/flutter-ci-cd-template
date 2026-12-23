import 'dart:convert';

/// What a value in a define file is, seen from the app that reads it.
enum DefineType {
  /// Read with `String.fromEnvironment`.
  text('text'),

  /// Read with `int.fromEnvironment`.
  number('number'),

  /// Read with `bool.fromEnvironment`.
  boolean('true/false');

  const DefineType(this.label);

  /// The word used in reports and messages.
  final String label;
}

/// One file for `--dart-define-from-file`: its keys and what kind of value
/// each one has. The values themselves are not kept.
class DefineFile {
  DefineFile({
    required this.path,
    required Map<String, DefineType> types,
    List<String> problems = const [],
    Map<String, DefineType> textAlsoReadableAs = const {},
  }) : types = Map.unmodifiable(types),
       problems = List.unmodifiable(problems),
       _textAlsoReadableAs = Map.unmodifiable(textAlsoReadableAs);

  final String path;

  /// The keys with a value the app can read, and the kind of that value.
  final Map<String, DefineType> types;

  /// What is wrong inside this file, without looking at the other files.
  final List<String> problems;

  /// For a key whose value is a whole number or `true`/`false` written in
  /// quotes: the kind it can be read as besides text.
  final Map<String, DefineType> _textAlsoReadableAs;

  /// Whether the app gets the value of [key] in this file when it reads it
  /// as [type], and not its default value.
  ///
  /// Everything can be read as text. A text value can be read as a number
  /// when it is a whole number in quotes (`"30"`), and as true/false when it
  /// is `"true"` or `"false"`. False for a key the file does not have.
  bool canBeReadAs(String key, DefineType type) {
    final has = types[key];
    if (has == null) return false;
    return type == DefineType.text ||
        has == type ||
        (has == DefineType.text && _textAlsoReadableAs[key] == type);
  }
}

/// Reads [contents], the text of a JSON define file.
///
/// A value that is a list, an object or `null` is a problem of the file
/// ([DefineFile.problems]), and so is a number with a fraction, because
/// `int.fromEnvironment` cannot read it. The key is then left out of
/// [DefineFile.types].
///
/// Throws a [FormatException] when the text is not JSON or not one object.
DefineFile parseDefineFile(String contents, {required String path}) {
  final Object? json;
  try {
    json = jsonDecode(contents);
  } on FormatException catch (error) {
    throw FormatException('$path is not JSON: ${error.message}');
  }
  if (json is! Map<String, Object?>) {
    throw FormatException(
      '$path must be one JSON object with a key for every define, '
      'for example {"API_URL": "https://example.com"}',
    );
  }

  final types = <String, DefineType>{};
  final textAlsoReadableAs = <String, DefineType>{};
  final problems = <String>[];
  for (final MapEntry(:key, :value) in json.entries) {
    if (key.trim().isEmpty) {
      problems.add('$path has a key without a name.');
      continue;
    }
    switch (value) {
      case String():
        types[key] = DefineType.text;
        // What int.fromEnvironment and bool.fromEnvironment make of it.
        if (value == 'true' || value == 'false') {
          textAlsoReadableAs[key] = DefineType.boolean;
        } else if (int.tryParse(value) != null) {
          textAlsoReadableAs[key] = DefineType.number;
        }
      case bool():
        types[key] = DefineType.boolean;
      case int():
        types[key] = DefineType.number;
      case double():
        problems.add(
          '"$key" in $path is a number with a fraction. '
          'int.fromEnvironment reads whole numbers only; '
          'write it in quotes and parse it in the app.',
        );
      case null:
        problems.add(
          '"$key" in $path is null. Leave the key out or give it a value.',
        );
      case List<Object?>():
        problems.add('"$key" in $path is a list. ${_scalarsOnly()}');
      default:
        problems.add('"$key" in $path is an object. ${_scalarsOnly()}');
    }
  }
  return DefineFile(
    path: path,
    types: types,
    problems: problems,
    textAlsoReadableAs: textAlsoReadableAs,
  );
}

String _scalarsOnly() => 'A define is text, a whole number or true/false.';

/// The outcome of comparing define files with each other.
class DefinesResult {
  DefinesResult({
    required List<DefineFile> files,
    required List<String> problems,
  }) : files = List.unmodifiable(files),
       problems = List.unmodifiable(problems);

  /// The files in the order they were given.
  final List<DefineFile> files;

  /// Everything that is wrong, first inside the files, then between them.
  final List<String> problems;

  bool get passed => problems.isEmpty;

  /// Every key of every file, sorted.
  List<String> get keys =>
      {for (final file in files) ...file.types.keys}.toList()..sort();

  /// A Markdown report: the verdict, the problems, and a table with one row
  /// per key and one column per file. It names keys and kinds of values and
  /// never a value.
  String toMarkdown() {
    final keys = this.keys;
    final out = StringBuffer()
      ..writeln('### Define files')
      ..writeln();

    if (passed) {
      out.writeln(
        'Passed: ${_count(keys.length, 'key')} in '
        '${_count(files.length, 'file')}.',
      );
    } else {
      out
        ..writeln('Failed: ${_count(problems.length, 'problem')}.')
        ..writeln();
      for (final problem in problems) {
        out.writeln('- $problem');
      }
    }

    if (keys.isNotEmpty) {
      out
        ..writeln()
        ..writeln('| Key | ${files.map((f) => '`${f.path}`').join(' | ')} |')
        ..writeln('| --- |${' --- |' * files.length}');
      for (final key in keys) {
        final cells = files.map((f) => f.types[key]?.label ?? 'missing');
        out.writeln('| `$key` | ${cells.join(' | ')} |');
      }
    }
    return out.toString();
  }

  static String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
}

/// Compares [files] with each other: every key has to be in every file, with
/// the same kind of value.
///
/// A key in [optional] may be missing from some files. Where it is present,
/// its kind still has to be the same.
DefinesResult checkDefineFiles(
  List<DefineFile> files, {
  Set<String> optional = const {},
}) {
  if (files.isEmpty) {
    throw ArgumentError.value(files, 'files', 'at least one file is needed');
  }
  final problems = [for (final file in files) ...file.problems];
  final keys = {for (final file in files) ...file.types.keys}.toList()..sort();

  for (final key in keys) {
    final having = [
      for (final file in files)
        if (file.types.containsKey(key)) file,
    ];
    if (!optional.contains(key)) {
      for (final file in files) {
        if (file.types.containsKey(key)) continue;
        // A key that is broken in this file was reported above.
        if (file.problems.any((p) => p.startsWith('"$key" in '))) continue;
        problems.add(
          '"$key" is in ${having.first.path} but not in ${file.path}. '
          'The app would use its default value there.',
        );
      }
    }
    final first = having.first;
    for (final file in having.skip(1)) {
      if (file.types[key] == first.types[key]) continue;
      problems.add(
        '"$key" is ${_a(first.types[key]!)} in ${first.path} and '
        '${_a(file.types[key]!)} in ${file.path}.',
      );
    }
  }
  return DefinesResult(files: files, problems: problems);
}

String _a(DefineType type) => switch (type) {
  DefineType.text => 'text',
  DefineType.number => 'a number',
  DefineType.boolean => 'true/false',
};
