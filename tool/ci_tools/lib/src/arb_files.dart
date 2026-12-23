import 'dart:convert';

/// One `.arb` file: the messages of one language.
class ArbFile {
  ArbFile({
    required this.path,
    required Map<String, String> messages,
    List<String> problems = const [],
  }) : messages = Map.unmodifiable(messages),
       problems = List.unmodifiable(problems);

  final String path;

  /// The messages by key, in the order of the file. Entries whose key starts
  /// with `@` describe a message or the file and are not messages.
  final Map<String, String> messages;

  /// What is wrong inside this file, without looking at the other files.
  final List<String> problems;
}

/// Reads [contents], the text of an `.arb` file.
///
/// A message that is not text is a problem of the file ([ArbFile.problems])
/// and is left out of [ArbFile.messages].
///
/// Throws a [FormatException] when the text is not JSON or not one object.
ArbFile parseArbFile(String contents, {required String path}) {
  final Object? json;
  try {
    json = jsonDecode(contents);
  } on FormatException catch (error) {
    throw FormatException('$path is not JSON: ${error.message}');
  }
  if (json is! Map<String, Object?>) {
    throw FormatException(
      '$path must be one JSON object with a key for every message, '
      'for example {"title": "Bookings"}',
    );
  }

  final messages = <String, String>{};
  final problems = <String>[];
  for (final MapEntry(:key, :value) in json.entries) {
    if (key.startsWith('@')) continue;
    if (value is String) {
      messages[key] = value;
    } else {
      problems.add('"$key" in $path is not text. A message is one text.');
    }
  }
  return ArbFile(path: path, messages: messages, problems: problems);
}

/// The placeholders of one message, or why it could not be read.
class MessagePlaceholders {
  const MessagePlaceholders(this.names) : error = null;

  const MessagePlaceholders.unreadable(String this.error) : names = const {};

  /// The names between braces: `name` of `{name}` and `count` of
  /// `{count, plural, ...}`, also those inside the cases of a plural or a
  /// select.
  final Set<String> names;

  /// What is wrong with the braces of the message, or null.
  final String? error;
}

/// Reads the placeholders of [message], written in the ICU message syntax
/// that `.arb` files use.
///
/// With [useEscaping], the `use-escaping` option of `flutter gen-l10n`, text
/// between single quotes that starts with a brace is plain text, and `''` is
/// one quote. Without it a single quote is a character like any other.
MessagePlaceholders readPlaceholders(
  String message, {
  bool useEscaping = false,
}) {
  final reader = _Reader(message, useEscaping: useEscaping);
  try {
    reader.text(depth: 0);
  } on FormatException catch (error) {
    return MessagePlaceholders.unreadable(error.message);
  }
  return MessagePlaceholders(reader.names);
}

class _Reader {
  _Reader(this._text, {required this.useEscaping});

  final String _text;
  final bool useEscaping;
  final names = <String>{};
  var _at = 0;

  static final _name = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');

  bool get _done => _at >= _text.length;

  /// Reads text up to its end, or up to the `}` that closes a case when
  /// [depth] is above 0. The `}` is left for the caller.
  void text({required int depth}) {
    while (!_done) {
      final char = _text[_at];
      if (char == '{') {
        _placeholder(depth);
      } else if (char == '}') {
        if (depth > 0) return;
        throw const FormatException('has a } without a { before it');
      } else if (useEscaping && char == "'") {
        _quote();
      } else {
        _at++;
      }
    }
    if (depth > 0) {
      throw const FormatException('has a { that is never closed');
    }
  }

  /// A single quote, with escaping on.
  void _quote() {
    final next = _at + 1 < _text.length ? _text[_at + 1] : '';
    if (next == "'") {
      _at += 2;
    } else if (next == '{' || next == '}') {
      final end = _text.indexOf("'", _at + 2);
      _at = end < 0 ? _text.length : end + 1;
    } else {
      _at++;
    }
  }

  /// `{name}`, `{name, type}`, `{name, type, style}` or
  /// `{name, plural, one{...} other{...}}`, starting at its `{`.
  void _placeholder(int depth) {
    _at++;
    final name = _upTo(',}{').trim();
    if (_done) throw const FormatException('has a { that is never closed');
    if (!_name.hasMatch(name)) {
      throw FormatException(
        name.isEmpty
            ? 'has a { without a name after it'
            : 'has "$name" between braces, which is not a name',
      );
    }
    if (_text[_at] == '{') {
      throw FormatException('has a { inside the braces of {$name}');
    }
    names.add(name);
    if (_text[_at] == '}') {
      _at++;
      return;
    }

    // After the name: the type, and for a plural or a select its cases.
    _at++;
    while (true) {
      _upTo('{}');
      if (_done) throw const FormatException('has a { that is never closed');
      if (_text[_at] == '}') {
        _at++;
        return;
      }
      _at++;
      text(depth: depth + 1);
      _at++;
    }
  }

  /// Moves to the next of the characters in [stops] and returns what was
  /// passed. Stops at the end of the text when there is none.
  String _upTo(String stops) {
    final from = _at;
    while (!_done && !stops.contains(_text[_at])) {
      _at++;
    }
    return _text.substring(from, _at);
  }
}

/// The numbers of one file for the table of the report.
class ArbFileCount {
  const ArbFileCount({
    required this.path,
    required this.messages,
    required this.untranslated,
    required this.leftOver,
  });

  final String path;

  /// Messages of the file that the template has as well. For the template:
  /// all its messages.
  final int messages;

  /// Messages of the template that the file does not have, or has as an
  /// empty text.
  final int untranslated;

  /// Messages of the file that the template does not have.
  final int leftOver;
}

/// The outcome of comparing translations with their template file.
class ArbResult {
  ArbResult({
    required this.template,
    required List<ArbFileCount> translations,
    required List<String> problems,
    required List<String> notes,
  }) : translations = List.unmodifiable(translations),
       problems = List.unmodifiable(problems),
       notes = List.unmodifiable(notes);

  final ArbFileCount template;

  /// One entry per translation, in the order the files were given.
  final List<ArbFileCount> translations;

  /// Everything that fails the check.
  final List<String> problems;

  /// What is worth a look and does not fail the check.
  final List<String> notes;

  bool get passed => problems.isEmpty;

  /// A Markdown report: the verdict, the problems, one row per file, and the
  /// notes. It names keys and placeholders and never the text of a message.
  String toMarkdown() {
    final out = StringBuffer()
      ..writeln('### Translations')
      ..writeln();

    if (passed) {
      out.writeln(
        'Passed: ${_count(template.messages, 'message')} in '
        '${_count(translations.length + 1, 'file')}.',
      );
    } else {
      out
        ..writeln('Failed: ${_count(problems.length, 'problem')}.')
        ..writeln();
      for (final problem in problems) {
        out.writeln('- $problem');
      }
    }

    out
      ..writeln()
      ..writeln('| File | Messages | Not translated | Not in the template |')
      ..writeln('| --- | ---: | ---: | ---: |')
      ..writeln('| `${template.path}` (template) | ${template.messages} | | |');
    for (final file in translations) {
      out.writeln(
        '| `${file.path}` | ${file.messages} | ${file.untranslated} '
        '| ${file.leftOver} |',
      );
    }

    if (notes.isNotEmpty) {
      out
        ..writeln()
        ..writeln('Listed, and not counted as problems:')
        ..writeln();
      for (final note in notes) {
        out.writeln('- $note');
      }
    }
    return out.toString();
  }
}

/// Compares every file of [translations] with [template], the file the
/// messages are written in first.
///
/// Problems:
/// - a message of the template that a translation does not have, or has as
///   an empty text. With [allowUntranslated] this is a note.
/// - a message of a translation that the template does not have.
/// - a translation with a placeholder the template message does not have.
/// - a message whose braces cannot be read.
///
/// A translation that leaves out a placeholder of the template is a note:
/// it can be what the translator meant.
ArbResult checkArbFiles(
  ArbFile template,
  List<ArbFile> translations, {
  bool allowUntranslated = false,
  bool useEscaping = false,
}) {
  final problems = [
    ...template.problems,
    for (final file in translations) ...file.problems,
  ];
  final notes = <String>[];

  // The placeholders of the template, read once. Null: not readable.
  final expected = <String, Set<String>?>{};
  for (final MapEntry(:key, :value) in template.messages.entries) {
    final read = readPlaceholders(value, useEscaping: useEscaping);
    expected[key] = read.error == null ? read.names : null;
    if (read.error != null) {
      problems.add('"$key" in ${template.path} ${read.error}.');
    }
  }

  final counts = <ArbFileCount>[];
  for (final file in translations) {
    final untranslated = [
      for (final key in template.messages.keys)
        if ((file.messages[key] ?? '').isEmpty && !_broken(file, key)) key,
    ];
    final leftOver = [
      for (final key in file.messages.keys)
        if (!template.messages.containsKey(key) && !_broken(template, key)) key,
    ];

    if (untranslated.isNotEmpty) {
      final line =
          '${file.path} has no text for '
          '${_count(untranslated.length, 'message')} of ${template.path}: '
          '${_keys(untranslated)}. The app shows the text of the template '
          'there.';
      (allowUntranslated ? notes : problems).add(line);
    }
    if (leftOver.isNotEmpty) {
      problems.add(
        '${file.path} has ${_count(leftOver.length, 'message')} that '
        '${template.path} does not have: ${_keys(leftOver)}. Nothing in the '
        'app asks for ${leftOver.length == 1 ? 'it' : 'them'}.',
      );
    }

    for (final MapEntry(:key, :value) in file.messages.entries) {
      if (value.isEmpty || !template.messages.containsKey(key)) continue;
      final read = readPlaceholders(value, useEscaping: useEscaping);
      if (read.error != null) {
        problems.add('"$key" in ${file.path} ${read.error}.');
        continue;
      }
      final wanted = expected[key];
      if (wanted == null) continue;
      final unknown = read.names.difference(wanted).toList()..sort();
      final unused = wanted.difference(read.names).toList()..sort();
      if (unknown.isNotEmpty) {
        problems.add(
          '"$key" in ${file.path} uses ${_placeholders(unknown)}, which the '
          'message in ${template.path} does not have'
          '${wanted.isEmpty ? '' : ' (it has ${_placeholders(wanted.toList()..sort())})'}.',
        );
      }
      if (unused.isNotEmpty) {
        notes.add(
          '"$key" in ${file.path} does not use ${_placeholders(unused)}.',
        );
      }
    }

    counts.add(
      ArbFileCount(
        path: file.path,
        messages: file.messages.keys
            .where((key) => template.messages.containsKey(key))
            .where((key) => file.messages[key]!.isNotEmpty)
            .length,
        untranslated: untranslated.length,
        leftOver: leftOver.length,
      ),
    );
  }

  return ArbResult(
    template: ArbFileCount(
      path: template.path,
      messages: template.messages.length,
      untranslated: 0,
      leftOver: 0,
    ),
    translations: counts,
    problems: problems,
    notes: notes,
  );
}

/// Whether [key] of [file] was already reported as not being text.
bool _broken(ArbFile file, String key) =>
    file.problems.any((problem) => problem.startsWith('"$key" in '));

String _keys(List<String> keys) => keys.map((key) => '`$key`').join(', ');

String _placeholders(List<String> names) =>
    names.map((name) => '{$name}').join(', ');

String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
