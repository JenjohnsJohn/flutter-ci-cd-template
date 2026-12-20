/// The executable lines of one source file and how many of them ran.
class FileCoverage {
  const FileCoverage(this.path, {required this.found, required this.hit})
    : assert(hit <= found);

  /// Path as written in the report, with forward slashes.
  final String path;

  /// Number of executable lines.
  final int found;

  /// Number of executable lines that ran at least once.
  final int hit;

  /// Lines that never ran.
  int get missed => found - hit;

  /// Line coverage in percent. A file without executable lines counts as
  /// fully covered.
  double get percent => found == 0 ? 100 : hit * 100 / found;
}

/// Reads the text of an lcov tracefile (`coverage/lcov.info`).
///
/// Only the `SF`, `DA` and `end_of_record` lines are used. The totals are
/// counted from the `DA` lines and not taken from `LF` / `LH`, because a file
/// can appear in several records (one per test file that loaded it) and its
/// lines must then be counted once.
///
/// Throws a [FormatException] when a line that is used cannot be read.
List<FileCoverage> parseLcov(String text) {
  // path -> line number -> ran at least once
  final files = <String, Map<int, bool>>{};
  Map<int, bool>? current;

  var number = 0;
  for (final raw in text.split('\n')) {
    number++;
    final line = raw.trim();
    if (line.startsWith('SF:')) {
      final path = line.substring(3).replaceAll(r'\', '/');
      if (path.isEmpty) {
        throw FormatException('SF without a path', raw, 0);
      }
      current = files.putIfAbsent(path, () => {});
    } else if (line.startsWith('DA:')) {
      if (current == null) {
        throw FormatException('line $number: DA before SF', raw, 0);
      }
      // DA:<line>,<hits>[,<checksum>]
      final parts = line.substring(3).split(',');
      final lineNumber = parts.isEmpty ? null : int.tryParse(parts[0]);
      final hits = parts.length < 2 ? null : int.tryParse(parts[1]);
      if (lineNumber == null || hits == null || lineNumber < 1 || hits < 0) {
        throw FormatException('line $number: cannot read "$line"', raw, 0);
      }
      current[lineNumber] = (current[lineNumber] ?? false) || hits > 0;
    } else if (line == 'end_of_record') {
      current = null;
    }
  }

  return [
    for (final MapEntry(key: path, value: lines) in files.entries)
      FileCoverage(
        path,
        found: lines.length,
        hit: lines.values.where((ran) => ran).length,
      ),
  ];
}
