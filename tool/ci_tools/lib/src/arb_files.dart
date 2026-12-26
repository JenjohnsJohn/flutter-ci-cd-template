import 'dart:convert';

/// One `.arb` file: the messages of one language.
class ArbFile {
  ArbFile({
    required this.path,
    required Map<String, String> messages,
    List<String> problems = const [],
    List<String> withoutMessage = const [],
    Map<String, Set<String>> described = const {},
    Map<String, Map<String, String>> types = const {},
    this.locale,
  }) : messages = Map.unmodifiable(messages),
       problems = List.unmodifiable(problems),
       withoutMessage = List.unmodifiable(withoutMessage),
       described = Map.unmodifiable(described),
       types = Map.unmodifiable(types);

  final String path;

  /// The messages by key, in the order of the file. Entries whose key starts
  /// with `@` describe a message or the file and are not messages.
  final Map<String, String> messages;

  /// What is wrong inside this file, without looking at the other files.
  final List<String> problems;

  /// The `@key` entries whose message `key` is not in this file, with their
  /// `@`, in the order of the file. Entries of the file itself, such as
  /// `@@locale`, are never listed.
  final List<String> withoutMessage;

  /// The placeholders that the `@key` entry of a message describes: the
  /// names under its `placeholders`, by the key of the message. A message
  /// without such an entry, or with one that describes no placeholder, is
  /// not in the map.
  final Map<String, Set<String>> described;

  /// The `type` that the `@key` entry of a message gives a placeholder, by
  /// the key of the message and the name of the placeholder. Only types
  /// that are a text are in the map.
  final Map<String, Map<String, String>> types;

  /// The text of the `@@locale` entry, or null when the file has none or
  /// has one that is not a text with something in it.
  final String? locale;
}

/// Reads [contents], the text of an `.arb` file.
///
/// A message that is not text is a problem of the file ([ArbFile.problems])
/// and is left out of [ArbFile.messages]. An `@@locale` that is not a text
/// with something in it is a problem as well.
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
  final withoutMessage = <String>[];
  final described = <String, Set<String>>{};
  final types = <String, Map<String, String>>{};
  String? locale;
  for (final MapEntry(:key, :value) in json.entries) {
    if (key.startsWith('@')) {
      if (key == '@@locale') {
        if (value is String && value.trim().isNotEmpty) {
          locale = value;
        } else {
          problems.add(
            '"@@locale" in $path must be the locale of the file as a text, '
            'for example "de".',
          );
        }
      }
      if (key.startsWith('@@')) continue;
      if (!json.containsKey(key.substring(1))) {
        withoutMessage.add(key);
      } else if (value is Map<String, Object?>) {
        final placeholders = value['placeholders'];
        if (placeholders is Map<String, Object?> && placeholders.isNotEmpty) {
          described[key.substring(1)] = placeholders.keys.toSet();
          final ofMessage = {
            for (final MapEntry(key: name, value: about)
                in placeholders.entries)
              if (about case {'type': final String type}) name: type,
          };
          if (ofMessage.isNotEmpty) types[key.substring(1)] = ofMessage;
        }
      }
      continue;
    }
    if (value is String) {
      messages[key] = value;
    } else {
      problems.add('"$key" in $path is not text. A message is one text.');
    }
  }
  return ArbFile(
    path: path,
    messages: messages,
    problems: problems,
    withoutMessage: withoutMessage,
    described: described,
    types: types,
    locale: locale,
  );
}

/// The placeholders of one message, or why it could not be read.
class MessagePlaceholders {
  const MessagePlaceholders(
    this.names, {
    this.withoutOther = const {},
    this.uses = const {},
  }) : error = null;

  const MessagePlaceholders.unreadable(String this.error)
    : names = const {},
      withoutOther = const {},
      uses = const {};

  /// The names between braces: `name` of `{name}` and `count` of
  /// `{count, plural, ...}`, also those inside the cases of a plural or a
  /// select.
  final Set<String> names;

  /// The plurals and selects that have no `other` case: the name between
  /// the braces and its kind (`plural`, `select` or `selectordinal`). The
  /// ICU message syntax asks for `other` in every one of them, also in a
  /// select that names every value in use today.
  final Map<String, String> withoutOther;

  /// What the message does with a placeholder beyond showing it, by its
  /// name: `plural`, `select` or `date`, which stands for `{day, date, ...}`
  /// and `{day, time, ...}`. `flutter gen-l10n` asks for a type that fits
  /// each of them. A `selectordinal` is not in the map, because
  /// `flutter gen-l10n` does not read one.
  final Map<String, Set<String>> uses;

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
  return MessagePlaceholders(
    reader.names,
    withoutOther: reader.withoutOther,
    uses: reader.uses,
  );
}

class _Reader {
  _Reader(this._text, {required this.useEscaping});

  final String _text;
  final bool useEscaping;
  final names = <String>{};
  final withoutOther = <String, String>{};
  final uses = <String, Set<String>>{};
  var _at = 0;

  static final _name = RegExp(r'^[A-Za-z_][A-Za-z0-9_]*$');
  static final _space = RegExp(r'\s+');
  static const _withCases = {'plural', 'select', 'selectordinal'};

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
    final type = _upTo(',{}').trim();
    final use = switch (type) {
      'plural' || 'select' => type,
      'date' || 'time' => 'date',
      _ => null,
    };
    if (use != null) uses.putIfAbsent(name, () => {}).add(use);
    final cases = _withCases.contains(type) ? <String>{} : null;
    while (true) {
      // What stands before the { of a case: `, one`, ` =0`, ` other`, and
      // before the first case of a plural perhaps `, offset:1 one`.
      final before = _upTo('{}');
      if (_done) throw const FormatException('has a { that is never closed');
      if (_text[_at] == '}') {
        _at++;
        break;
      }
      cases?.add(before.replaceAll(',', ' ').trim().split(_space).last);
      _at++;
      text(depth: depth + 1);
      _at++;
    }
    if (cases != null && !cases.contains('other')) {
      withoutOther.putIfAbsent(name, () => type);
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
/// - a plural or a select without the case `other`, in any file.
/// - an `@@locale` that the name of its file does not end with, and two
///   files of the same locale. `flutter gen-l10n` stops for both.
/// - a placeholder whose `type` in the `@key` entry does not fit its use:
///   a plural needs `num` or `int`, a select `String`, a date or a time
///   `DateTime`. And a placeholder with two of those uses. `flutter
///   gen-l10n` stops for these too.
///
/// Notes: a translation that leaves out a placeholder of the template, which
/// can be what the translator meant, an `@key` entry whose message is not
/// in its file, an `@key` entry that describes a placeholder its message
/// does not use, and one that describes some placeholders of its message
/// and not all of them.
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
  problems.addAll(_locales([template, ...translations]));
  final notes = <String>[];

  // The placeholders of the template, read once. Null: not readable.
  final expected = <String, Set<String>?>{};
  for (final MapEntry(:key, :value) in template.messages.entries) {
    final read = readPlaceholders(value, useEscaping: useEscaping);
    expected[key] = read.error == null ? read.names : null;
    if (read.error != null) {
      problems.add('"$key" in ${template.path} ${read.error}.');
    }
    problems.addAll(_withoutOther(key, template.path, read));
    if (read.error == null) notes.addAll(_notUsed(template, key, read.names));
  }
  if (template.withoutMessage.isNotEmpty) notes.add(_withoutMessage(template));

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
      problems.addAll(_withoutOther(key, file.path, read));
      notes.addAll(_notUsed(file, key, read.names));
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

    if (file.withoutMessage.isNotEmpty) notes.add(_withoutMessage(file));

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

  problems.addAll(_types(template, translations, useEscaping: useEscaping));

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

/// The problems with the locales of [files]: an `@@locale` that disagrees
/// with the name of its file, then the locales that more than one file has.
List<String> _locales(List<ArbFile> files) {
  final problems = <String>[];
  final byLocale = <String, List<String>>{};
  for (final file in files) {
    final inName = _localesInName(file.path);
    final locale = file.locale;
    if (locale != null &&
        inName.isNotEmpty &&
        !inName.contains(locale.toLowerCase())) {
      problems.add(
        '"@@locale" in ${file.path} is `$locale`, and the name of the file '
        'does not end with `_$locale`. flutter gen-l10n stops when the two '
        'disagree; a copied file often keeps the line of the file it was '
        'copied from.',
      );
    }
    // What gen-l10n takes: the entry, and without it the name.
    final key = locale?.toLowerCase() ?? (inName.isEmpty ? null : inName.first);
    if (key != null) byLocale.putIfAbsent(key, () => []).add(file.path);
  }
  for (final MapEntry(key: locale, value: paths) in byLocale.entries) {
    if (paths.length < 2) continue;
    problems.add(
      'The locale `$locale` has ${paths.length} files: ${paths.join(', ')}. '
      'flutter gen-l10n takes one file for a locale.',
    );
  }
  return problems;
}

/// What the name of the file at [path] can say about its locale, in lower
/// case: everything after each underscore of the name, the longest first.
/// `my_app_pt_BR.arb` gives `app_pt_br`, `pt_br` and `br`. Empty for a name
/// without an underscore.
List<String> _localesInName(String path) {
  var name = path.replaceAll(r'\', '/').split('/').last.toLowerCase();
  if (name.endsWith('.arb')) name = name.substring(0, name.length - 4);
  final found = <String>[];
  for (var at = name.indexOf('_'); at >= 0; at = name.indexOf('_', at + 1)) {
    if (at + 1 < name.length) found.add(name.substring(at + 1));
  }
  return found;
}

/// One placeholder as `flutter gen-l10n` keeps it: the one of the template,
/// shared by every file that says nothing about it, or the one a
/// translation describes in its own `@key` entry.
class _Kept {
  _Kept(this.name, this.type, this.describedIn);

  final String name;

  /// The `type` of the entry, or null when no entry gives one.
  final String? type;

  /// The file whose entry gives the type.
  final String? describedIn;

  /// `plural`, `select` and `date`, each with the first file that has it.
  final uses = <String, String>{};
}

const _fits = {
  'plural': {'num', 'int'},
  'select': {'String'},
  'date': {'DateTime'},
};

const _asRead = {
  'plural': 'has a plural on',
  'select': 'has a select on',
  'date': 'formats a date or a time with',
};

const _needs = {
  'plural': 'a plural on anything but `num` or `int`',
  'select': 'a select on anything but `String`',
  'date': 'a date or a time on anything but `DateTime`',
};

/// The problems with the types of placeholders: a `type` in an `@key`
/// entry that does not fit what a message does with the placeholder, and a
/// placeholder that is used in two ways. Messages of the template only,
/// in its order; a translation counts where it has a text for one.
///
/// A translation that describes a placeholder in its own entry is judged
/// by that entry, any other by the entry of the template, which is how
/// `flutter gen-l10n` picks the placeholder.
List<String> _types(
  ArbFile template,
  List<ArbFile> translations, {
  required bool useEscaping,
}) {
  final problems = <String>[];
  for (final key in template.messages.keys) {
    final shared = <String, _Kept>{};
    final own = <_Kept>[];
    for (final file in [template, ...translations]) {
      final text = file.messages[key] ?? '';
      if (text.isEmpty) continue;
      final read = readPlaceholders(text, useEscaping: useEscaping);
      final ownHere = <String, _Kept>{};
      for (final MapEntry(key: name, value: uses) in read.uses.entries) {
        final _Kept kept;
        if (file != template && (file.described[key] ?? {}).contains(name)) {
          kept = ownHere.putIfAbsent(name, () {
            final made = _Kept(name, file.types[key]?[name], file.path);
            own.add(made);
            return made;
          });
        } else {
          kept = shared.putIfAbsent(
            name,
            () => _Kept(name, template.types[key]?[name], template.path),
          );
        }
        for (final use in uses) {
          kept.uses.putIfAbsent(use, () => file.path);
        }
      }
    }
    for (final kept in [...shared.values, ...own]) {
      final name = kept.name;
      if (kept.uses.length > 1) {
        final ways = [
          for (final MapEntry(key: use, value: path) in kept.uses.entries)
            'a ${use == 'date' ? 'date or a time' : use} ($path)',
        ];
        problems.add(
          '{$name} of "$key" is used in ${ways.join(' and in ')}. flutter '
          'gen-l10n stops for a placeholder with more than one of these '
          'uses.',
        );
        continue;
      }
      final type = kept.type;
      if (type == null) continue;
      final MapEntry(key: use, value: path) = kept.uses.entries.single;
      if (_fits[use]!.contains(type)) continue;
      problems.add(
        '"$key" in $path ${_asRead[use]} {$name}, and "@$key" in '
        '${kept.describedIn} gives {$name} the type `$type`. flutter '
        'gen-l10n stops for ${_needs[use]}.',
      );
    }
  }
  return problems;
}

/// One problem for every plural or select of the message without `other`.
Iterable<String> _withoutOther(
  String key,
  String path,
  MessagePlaceholders read,
) => [
  for (final MapEntry(key: name, value: kind) in read.withoutOther.entries)
    '"$key" in $path has a $kind on {$name} without the case `other`, the '
        'text for every value that the other cases do not name.',
];

/// The notes about the `@key` entry of the message [key] in [file], whose
/// text has the placeholders [used]: the placeholders the entry describes
/// and the message does not have, then the ones the message has and the
/// entry does not describe. Nothing for a message whose entry describes no
/// placeholder at all: such an entry does not set out to list them.
Iterable<String> _notUsed(ArbFile file, String key, Set<String> used) {
  final described = file.described[key];
  if (described == null) return const [];
  final notUsed = described.difference(used).toList()..sort();
  final notDescribed = used.difference(described).toList()..sort();
  return [
    if (notUsed.isNotEmpty)
      '"@$key" in ${file.path} describes ${_placeholders(notUsed)}, which '
          'the message does not use.',
    if (notDescribed.isNotEmpty)
      '"@$key" in ${file.path} does not describe '
          '${_placeholders(notDescribed)}, which the message uses.',
  ];
}

/// The note about the `@key` entries of [file] without a message.
String _withoutMessage(ArbFile file) {
  final entries = file.withoutMessage;
  return '${file.path} describes ${_count(entries.length, 'message')} it '
      'does not have: ${_keys(entries)}. '
      '${entries.length == 1 ? 'It is' : 'They are'} usually what is left of '
      'a key that was renamed or removed.';
}

String _keys(List<String> keys) => keys.map((key) => '`$key`').join(', ');

String _placeholders(List<String> names) =>
    names.map((name) => '{$name}').join(', ');

String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
