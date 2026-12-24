/// What `check_arb` takes from `l10n.yaml`, the options file of
/// `flutter gen-l10n`. A field is null when the file does not set it.
class L10nOptions {
  const L10nOptions({this.arbDir, this.templateArbFile, this.useEscaping});

  /// `arb-dir`: the directory of the `.arb` files, relative to the
  /// directory of `l10n.yaml`.
  final String? arbDir;

  /// `template-arb-file`: the file the messages are written in first, by
  /// its name inside [arbDir].
  final String? templateArbFile;

  /// `use-escaping`: whether quoted braces are plain text.
  final bool? useEscaping;
}

/// Reads [contents], the text of an `l10n.yaml`.
///
/// This is not a YAML reader. `l10n.yaml` is a flat list of `key: value`
/// lines, and that is what is read: the three keys of [L10nOptions], each
/// with its value on the same line. Comments, the other options of
/// `gen-l10n` and everything that is indented are passed over.
///
/// Throws a [FormatException] when one of the three keys is there twice,
/// has no value on its line or, for `use-escaping`, a value that is neither
/// `true` nor `false`.
L10nOptions readL10nYaml(String contents, {required String path}) {
  const keys = {'arb-dir', 'template-arb-file', 'use-escaping'};
  final values = <String, String>{};

  for (final line in contents.split('\n')) {
    // An indented line belongs to the value of another key.
    if (line.startsWith(' ') || line.startsWith('\t')) continue;
    final colon = line.indexOf(':');
    if (colon < 0) continue;
    final key = line.substring(0, colon).trim();
    if (!keys.contains(key)) continue;
    if (values.containsKey(key)) {
      throw FormatException('$path has $key twice');
    }
    final value = _value(line.substring(colon + 1));
    if (value == null) {
      throw FormatException('$path: $key needs its value on the same line');
    }
    values[key] = value;
  }

  // YAML reads True and TRUE as true as well, and nothing else.
  const yes = {'true', 'True', 'TRUE'};
  const no = {'false', 'False', 'FALSE'};
  final escaping = values['use-escaping'];
  if (escaping != null && !yes.contains(escaping) && !no.contains(escaping)) {
    throw FormatException(
      '$path: use-escaping must be true or false, not "$escaping"',
    );
  }
  return L10nOptions(
    arbDir: values['arb-dir'],
    templateArbFile: values['template-arb-file'],
    useEscaping: escaping == null ? null : yes.contains(escaping),
  );
}

/// The value after the colon: without the space around it, without a
/// comment after it and without the quotes around it. Null when there is
/// nothing, or something that goes on in the next lines.
String? _value(String rest) {
  var text = rest.trim();
  if (text.isEmpty) return null;

  final quote = text[0];
  if (quote == '"' || quote == "'") {
    final end = text.indexOf(quote, 1);
    if (end < 0) return null;
    final after = text.substring(end + 1).trim();
    if (after.isNotEmpty && !after.startsWith('#')) return null;
    final inside = text.substring(1, end);
    return inside.isEmpty ? null : inside;
  }

  // Without quotes a comment starts at a # that has a space before it.
  final comment = RegExp(r'\s#').firstMatch(text);
  if (comment != null) text = text.substring(0, comment.start).trim();
  if (text.isEmpty || text.startsWith('#')) return null;
  // A block (| or >), a list or a map is not one value on this line.
  if ('|>[{&*!'.contains(text[0])) return null;
  return text;
}
