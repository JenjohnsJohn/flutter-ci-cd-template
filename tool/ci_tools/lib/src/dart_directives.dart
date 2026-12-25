/// Whether a Dart file holds nothing but directives (`library`, `import`,
/// `export`, `part`, `part of`) and comments.
///
/// Nothing in such a file can run, so it is never in a coverage report,
/// however well the code it exports is tested. An empty file counts too.
///
/// This is a reading of the text, not a parser, and it only says yes when it
/// is sure: a directive with an annotation in front, a string it does not
/// expect in a directive (an interpolation, three quotes) or anything else it
/// does not know gives false.
bool hasOnlyDirectives(String source) {
  final statements = _statements(source);
  if (statements == null) return false;
  return statements.every(_isDirective);
}

/// A string, once [_statements] is done with it.
const _string = '\u0000';

final _word = r'[A-Za-z_$][\w$]*';
final _dotted = '$_word(?:\\s*\\.\\s*$_word)*';
final _library = RegExp('^library(?:\\s+$_dotted)?\$');
final _part = RegExp(
  '^part\\s*(?:$_string|\\s+of\\s*$_string|\\s+of\\s+$_dotted)\$',
);
final _importOrExport = RegExp(
  '^(?:import|export)\\s*$_string'
  // import 'a.dart' if (dart.library.io) 'b.dart'
  '(?:\\s*if\\s*\\(\\s*$_dotted\\s*(?:==\\s*$_string\\s*)?\\)\\s*$_string)*'
  '(?:\\s*deferred)?'
  '(?:\\s*as\\s+$_word)?'
  '(?:\\s*(?:show|hide)\\s+$_word(?:\\s*,\\s*$_word)*)*\$',
);

bool _isDirective(String statement) =>
    _library.hasMatch(statement) ||
    _part.hasMatch(statement) ||
    _importOrExport.hasMatch(statement);

/// The text between the semicolons of [source], without comments and with
/// every string replaced by [_string]. Null when the text ends inside a
/// comment or a string, when a string is not a plain one, or when something
/// follows the last semicolon.
List<String>? _statements(String source) {
  final statements = <String>[];
  final current = StringBuffer();
  var i = 0;
  while (i < source.length) {
    final char = source[i];
    if (source.startsWith('//', i)) {
      final end = source.indexOf('\n', i);
      if (end < 0) break;
      i = end;
    } else if (source.startsWith('/*', i)) {
      // Block comments nest in Dart.
      var depth = 1;
      i += 2;
      while (depth > 0) {
        if (i >= source.length) return null;
        if (source.startsWith('/*', i)) {
          depth++;
          i += 2;
        } else if (source.startsWith('*/', i)) {
          depth--;
          i += 2;
        } else {
          i++;
        }
      }
      // A comment separates two words like a space does.
      current.write(' ');
    } else if (char == "'" || char == '"') {
      final end = _endOfString(source, i);
      if (end == null) return null;
      current.write(_string);
      i = end;
    } else if (char == ';') {
      statements.add(current.toString().trim());
      current.clear();
      i++;
    } else if (char == _string) {
      return null;
    } else {
      current.write(char);
      i++;
    }
  }
  if (current.toString().trim().isNotEmpty) return null;
  return statements;
}

/// The index after the string that starts with the quote at [start], or null
/// when it does not end on its line or is not a plain string.
int? _endOfString(String source, int start) {
  final quote = source[start];
  for (var i = start + 1; i < source.length; i++) {
    final char = source[i];
    if (char == quote) return i + 1;
    if (char == '\n' || char == r'$' || char == r'\') return null;
  }
  return null;
}
