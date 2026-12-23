import 'define_files.dart';

/// One place in the code that asks for a define: a call of
/// `String.fromEnvironment`, `int.fromEnvironment`, `bool.fromEnvironment`
/// or `bool.hasEnvironment`.
class DefineRead {
  const DefineRead({
    required this.key,
    required this.type,
    required this.path,
    required this.line,
  });

  /// The name that is asked for, or `null` when the call does not name it
  /// with one plain text, for example `String.fromEnvironment(name)`.
  final String? key;

  /// The kind of value the call reads. `null` for `bool.hasEnvironment`,
  /// which only asks whether the key is there.
  final DefineType? type;

  final String path;

  /// The line of the call, counted from 1.
  final int line;

  /// The call as it is written in the code, without its arguments.
  String get call => switch (type) {
    DefineType.text => 'String.fromEnvironment',
    DefineType.number => 'int.fromEnvironment',
    DefineType.boolean => 'bool.fromEnvironment',
    null => 'bool.hasEnvironment',
  };

  String get where => '$path:$line';
}

final _call = RegExp(
  r'(?<![\w$.])(String|int|bool)\s*\.\s*(fromEnvironment|hasEnvironment)\s*\(',
);

/// Finds the defines that [source], the text of a Dart file, asks for.
///
/// Comments and the text of string literals are not searched, so a call that
/// is only mentioned in a doc comment does not count. Code inside `${...}`
/// of a string is searched.
List<DefineRead> findDefineReads(String source, {required String path}) {
  final code = _codeOnly(source);
  final reads = <DefineRead>[];
  var line = 1;
  var counted = 0;

  for (final match in _call.allMatches(code)) {
    final receiver = match[1]!;
    final hasEnvironment = match[2] == 'hasEnvironment';
    // Only bool has hasEnvironment.
    if (hasEnvironment && receiver != 'bool') continue;

    for (; counted < match.start; counted++) {
      if (code.codeUnitAt(counted) == _newline) line++;
    }
    reads.add(
      DefineRead(
        key: _plainKey(source, code, match.end),
        type: hasEnvironment
            ? null
            : switch (receiver) {
                'String' => DefineType.text,
                'int' => DefineType.number,
                _ => DefineType.boolean,
              },
        path: path,
        line: line,
      ),
    );
  }
  return reads;
}

/// The first argument of a call when it is one string literal without
/// interpolation or escapes, else `null`. [start] is the index after `(`.
String? _plainKey(String source, String code, int start) {
  var i = _skipSpace(code, start);
  if (i >= code.length) return null;

  var raw = false;
  if (code.codeUnitAt(i) == _r && i + 1 < code.length) {
    final next = code.codeUnitAt(i + 1);
    if (next == _single || next == _double) {
      raw = true;
      i++;
    }
  }
  final quote = code.codeUnitAt(i);
  if (quote != _single && quote != _double) return null;

  // The text of a literal is blanked in [code], so the next quote ends it.
  final end = code.indexOf(String.fromCharCode(quote), i + 1);
  if (end <= i + 1) return null; // No end, an empty key or a ''' literal.

  final key = source.substring(i + 1, end);
  if (!raw && (key.contains(r'$') || key.contains(r'\'))) return null;

  // 'A' 'B' and 'A' + b are not one plain text.
  final after = _skipSpace(code, end + 1);
  if (after >= code.length) return null;
  final next = code.codeUnitAt(after);
  return next == _comma || next == _closeParen ? key : null;
}

int _skipSpace(String code, int from) {
  var i = from;
  while (i < code.length && _isSpace(code.codeUnitAt(i))) {
    i++;
  }
  return i;
}

bool _isSpace(int unit) =>
    unit == _space || unit == _newline || unit == _tab || unit == _return;

/// [source] with every comment and the text of every string literal replaced
/// by spaces. Quotes, line ends and all offsets stay as they are.
String _codeOnly(String source) {
  final scanner = _Scanner(source);
  scanner.code(0, insideInterpolation: false);
  return String.fromCharCodes(scanner.out);
}

class _Scanner {
  _Scanner(String source)
    : _in = source.codeUnits,
      out = source.codeUnits.toList();

  final List<int> _in;
  final List<int> out;

  int _at(int i) => i >= 0 && i < _in.length ? _in[i] : -1;

  void _blank(int i) {
    if (_in[i] != _newline && _in[i] != _return) out[i] = _space;
  }

  /// Scans code from [start]. Inside `${...}` it returns the index after
  /// the closing brace, else the length of the source.
  int code(int start, {required bool insideInterpolation}) {
    var depth = 0;
    var i = start;
    while (i < _in.length) {
      final unit = _in[i];
      if (unit == _slash && _at(i + 1) == _slash) {
        while (i < _in.length && _in[i] != _newline) {
          _blank(i++);
        }
      } else if (unit == _slash && _at(i + 1) == _star) {
        i = _blockComment(i);
      } else if (unit == _single || unit == _double) {
        final raw = _at(i - 1) == _r && !_isWord(_at(i - 2));
        i = _string(i, raw: raw);
      } else if (unit == _openBrace) {
        depth++;
        i++;
      } else if (unit == _closeBrace) {
        depth--;
        i++;
        if (insideInterpolation && depth == 0) return i;
      } else {
        i++;
      }
    }
    return i;
  }

  /// Block comments nest in Dart.
  int _blockComment(int start) {
    var depth = 0;
    var i = start;
    while (i < _in.length) {
      if (_in[i] == _slash && _at(i + 1) == _star) {
        depth++;
        _blank(i);
        _blank(i + 1);
        i += 2;
      } else if (_in[i] == _star && _at(i + 1) == _slash) {
        depth--;
        _blank(i);
        _blank(i + 1);
        i += 2;
        if (depth == 0) break;
      } else {
        _blank(i++);
      }
    }
    return i;
  }

  /// Scans the literal whose first quote is at [start] and returns the index
  /// after its last quote.
  int _string(int start, {required bool raw}) {
    final quote = _in[start];
    final triple = _at(start + 1) == quote && _at(start + 2) == quote;
    var i = start + (triple ? 3 : 1);

    while (i < _in.length) {
      final unit = _in[i];
      if (unit == quote) {
        if (!triple) return i + 1;
        if (_at(i + 1) == quote && _at(i + 2) == quote) return i + 3;
        _blank(i++);
      } else if (unit == _newline && !triple) {
        return i; // Not valid Dart; do not swallow the rest of the file.
      } else if (!raw && unit == _backslash && i + 1 < _in.length) {
        _blank(i);
        _blank(i + 1);
        i += 2;
      } else if (!raw && unit == _dollar && _at(i + 1) == _openBrace) {
        _blank(i);
        i = code(i + 1, insideInterpolation: true);
      } else {
        _blank(i++);
      }
    }
    return i;
  }

  static bool _isWord(int unit) =>
      (unit >= 0x30 && unit <= 0x39) ||
      (unit >= 0x41 && unit <= 0x5a) ||
      (unit >= 0x61 && unit <= 0x7a) ||
      unit == 0x5f ||
      unit == _dollar;
}

const _newline = 0x0a;
const _return = 0x0d;
const _tab = 0x09;
const _space = 0x20;
const _double = 0x22;
const _dollar = 0x24;
const _single = 0x27;
const _closeParen = 0x29;
const _star = 0x2a;
const _comma = 0x2c;
const _slash = 0x2f;
const _backslash = 0x5c;
const _r = 0x72;
const _openBrace = 0x7b;
const _closeBrace = 0x7d;

/// The outcome of comparing what the code asks for with the define files.
class DefineReadsResult {
  DefineReadsResult({
    required List<DefineFile> files,
    required List<DefineRead> reads,
    required List<String> problems,
    required List<String> unread,
  }) : files = List.unmodifiable(files),
       reads = List.unmodifiable(reads),
       problems = List.unmodifiable(problems),
       unread = List.unmodifiable(unread);

  final List<DefineFile> files;

  /// Every call that was found, in the order of the files and lines.
  final List<DefineRead> reads;

  final List<String> problems;

  /// Keys that are in a file and that no call in the code names. Not a
  /// problem: a native build script can read a define as well.
  final List<String> unread;

  bool get passed => problems.isEmpty;

  /// The calls that do not name their key with one plain text.
  List<DefineRead> get unnamed => [
    for (final read in reads)
      if (read.key == null) read,
  ];

  /// A Markdown report: the verdict, the problems, one row per key the code
  /// asks for, and what could not be checked. It never shows a value.
  String toMarkdown() {
    final named = <String, List<DefineRead>>{};
    for (final read in reads) {
      final key = read.key;
      if (key != null) named.putIfAbsent(key, () => []).add(read);
    }
    final keys = named.keys.toList()..sort();
    final out = StringBuffer()
      ..writeln('### Defines the code asks for')
      ..writeln();

    if (passed) {
      out.writeln(
        'Passed: ${_count(keys.length, 'key')} in '
        '${_count(reads.length - unnamed.length, 'call')}.',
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
        ..writeln('| Key | Read with | Where |')
        ..writeln('| --- | --- | --- |');
      for (final key in keys) {
        final calls = {for (final read in named[key]!) '`${read.call}`'};
        final places = named[key]!.map((read) => '`${read.where}`');
        out.writeln('| `$key` | ${calls.join(', ')} | ${places.join(', ')} |');
      }
    }
    if (unnamed.isNotEmpty) {
      out
        ..writeln()
        ..writeln(
          'Not checked, because the key is not one plain text: '
          '${unnamed.map((read) => '`${read.where}`').join(', ')}.',
        );
    }
    if (unread.isNotEmpty) {
      out
        ..writeln()
        ..writeln(
          'In the files and not asked for by the code that was searched: '
          '${unread.map((key) => '`$key`').join(', ')}.',
        );
    }
    return out.toString();
  }

  static String _count(int n, String noun) => '$n $noun${n == 1 ? '' : 's'}';
}

/// Compares [reads], the calls found in the code, with [files].
///
/// A problem is a key the code asks for that no file has, and a key the
/// code reads as a number or as true/false while a file has a value that
/// cannot be read that way. A key in [optional] may be in no file.
///
/// Reading a number or `true` with `String.fromEnvironment` is fine: every
/// define reaches the app as text.
DefineReadsResult checkDefineReads(
  List<DefineFile> files,
  List<DefineRead> reads, {
  Set<String> optional = const {},
}) {
  if (files.isEmpty) {
    throw ArgumentError.value(files, 'files', 'at least one file is needed');
  }
  final problems = <String>[];
  final missing = <String>{};
  final mismatched = <String>{};
  final asked = <String>{};

  for (final read in reads) {
    final key = read.key;
    if (key == null) continue;
    asked.add(key);

    final having = [
      for (final file in files)
        if (file.types.containsKey(key)) file,
    ];
    if (having.isEmpty) {
      // A key that is broken in a file is that file's problem.
      final broken = files.any(
        (file) => file.problems.any((p) => p.startsWith('"$key" in ')),
      );
      if (!broken && !optional.contains(key) && missing.add(key)) {
        final consequence = read.type == null
            ? 'It would always be false.'
            : 'The app would always use its default value.';
        problems.add(
          '"$key" is read in ${read.where} with ${read.call} and is in no '
          'define file. $consequence',
        );
      }
      continue;
    }

    final type = read.type;
    if (type == null || type == DefineType.text) continue;
    for (final file in having) {
      if (file.canBeReadAs(key, type)) continue;
      if (!mismatched.add('$key\n${read.call}\n${file.path}')) continue;
      problems.add(
        '"$key" is read in ${read.where} with ${read.call}, but its value '
        'in ${file.path} is ${_whatItIs(file, key, type)}. '
        'The app would use its default value there.',
      );
    }
  }

  final inFiles = {for (final file in files) ...file.types.keys};
  final unread = inFiles.difference(asked).toList()..sort();
  return DefineReadsResult(
    files: files,
    reads: reads,
    problems: problems,
    unread: unread,
  );
}

String _whatItIs(DefineFile file, String key, DefineType wanted) {
  return switch (file.types[key]!) {
    DefineType.number => 'a number',
    DefineType.boolean => 'true/false',
    DefineType.text =>
      wanted == DefineType.number
          ? 'text that is not a whole number'
          : 'text that is not true or false',
  };
}
