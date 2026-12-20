/// A small glob for paths with forward slashes.
///
/// - `*` matches any characters inside one path segment,
/// - `**` matches any characters across segments, and `**/` also matches no
///   directory at all (`**/*.g.dart` matches `a.g.dart` and `lib/a.g.dart`),
/// - `?` matches one character that is not a slash.
///
/// A pattern has to match the whole path.
class Glob {
  Glob(this.pattern) : _expression = _compile(pattern);

  final String pattern;
  final RegExp _expression;

  bool matches(String path) => _expression.hasMatch(path.replaceAll(r'\', '/'));

  static RegExp _compile(String pattern) {
    final out = StringBuffer('^');
    var i = 0;
    while (i < pattern.length) {
      final char = pattern[i];
      if (pattern.startsWith('**/', i)) {
        out.write('(?:.*/)?');
        i += 3;
      } else if (pattern.startsWith('**', i)) {
        out.write('.*');
        i += 2;
      } else if (char == '*') {
        out.write('[^/]*');
        i++;
      } else if (char == '?') {
        out.write('[^/]');
        i++;
      } else {
        out.write(RegExp.escape(char));
        i++;
      }
    }
    out.write(r'$');
    return RegExp(out.toString());
  }

  @override
  String toString() => pattern;
}
