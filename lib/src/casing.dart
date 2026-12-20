/// Case helpers shared by the generator and the Jinja filters.
List<String> words(String s) => s
    .replaceAllMapped(RegExp(r'([a-z0-9])([A-Z])'), (m) => '${m[1]} ${m[2]}')
    .split(RegExp(r'[^A-Za-z0-9]+'))
    .where((w) => w.isNotEmpty)
    .map((w) => w.toLowerCase())
    .toList();

String pascal(String s) =>
    words(s).map((w) => w[0].toUpperCase() + w.substring(1)).join();

String camel(String s) {
  final p = pascal(s);
  return p.isEmpty ? p : p[0].toLowerCase() + p.substring(1);
}

String snake(String s) => words(s).join('_');

const _reserved = {
  'abstract',
  'as',
  'assert',
  'async',
  'await',
  'break',
  'case',
  'catch',
  'class',
  'const',
  'continue',
  'default',
  'do',
  'else',
  'enum',
  'extends',
  'false',
  'final',
  'finally',
  'for',
  'if',
  'in',
  'is',
  'new',
  'null',
  'rethrow',
  'return',
  'static',
  'super',
  'switch',
  'this',
  'throw',
  'true',
  'try',
  'var',
  'void',
  'while',
  'with',
  'late',
  'required',
  'type',
  'import',
};

/// Escapes [s] for use inside a single-quoted Dart string literal.
String escapeDart(String s) =>
    s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$');

/// Returns [name], or [name]2, [name]3… when it is already in [used].
String uniqueName(String name, Set<String> used) {
  var n = name, i = 2;
  while (!used.add(n)) {
    n = '$name${i++}';
  }
  return n;
}

/// Safe Dart identifier for a field / parameter.
String dartIdent(String raw, {bool convert = true}) {
  var n = convert ? camel(raw) : raw.replaceAll(RegExp(r'[^A-Za-z0-9_]'), '_');
  if (n.isEmpty) n = 'value';
  if (RegExp(r'^[0-9]').hasMatch(n)) n = 'n$n';
  if (_reserved.contains(n)) n = '${n}Value';
  return n;
}
