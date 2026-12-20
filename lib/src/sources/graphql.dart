import '../casing.dart';

// =============================================================================
// Minimal, dependency-free GraphQL SDL + operation parser.
//
// Scope (deliberately small, deterministic): object/interface/input/enum/
// scalar/union definitions, operation variables with defaults, nested selection
// sets, aliases, inline fragments. Named fragments are not supported (the field
// falls back to `dynamic`).
// =============================================================================

class GqlType {
  GqlType(this.name, {this.nonNull = false, this.inner});
  final String name; // base name, or 'LIST' for lists
  final bool nonNull;
  final GqlType? inner;
  bool get isList => inner != null;
  String get base => isList ? inner!.base : name;
}

class GqlField {
  GqlField(this.name, this.type);
  final String name;
  final GqlType type;
}

class Sdl {
  final Map<String, List<GqlField>> objects = {}; // type + interface + input
  final Set<String> enums = {};
  final Set<String> scalars = {};
  final Set<String> unions = {};
  final Map<String, String> roots = {
    'query': 'Query',
    'mutation': 'Mutation',
    'subscription': 'Subscription',
  };
}

class _Tok {
  _Tok(this.text, this.start, this.end);
  final String text;
  final int start, end;
  bool get isString => text.startsWith('"');
}

List<_Tok> _lex(String src) {
  final re = RegExp(
    r'#[^\n]*|"""[\s\S]*?"""|"(?:\\.|[^"\\])*"|\.\.\.|[A-Za-z_]\w*|-?\d+(?:\.\d+)?(?:[eE][+-]?\d+)?|[{}()\[\]:!=$@&|]',
  );
  return [
    for (final m in re.allMatches(src))
      if (!m[0]!.startsWith('#')) _Tok(m[0]!, m.start, m.end),
  ];
}

class _Cur {
  _Cur(this.src) : toks = _lex(src);
  final String src;
  final List<_Tok> toks;
  int i = 0;
  bool get done => i >= toks.length;
  String get peek => done ? '' : toks[i].text;
  _Tok next() => toks[i++];
  bool eat(String t) {
    if (peek == t) {
      i++;
      return true;
    }
    return false;
  }

  void expect(String t) {
    if (!eat(t)) {
      throw FormatException(
        'GraphQL: expected "$t" but found "${peek.isEmpty ? 'end of input' : peek}"',
      );
    }
  }

  void skipStrings() {
    while (!done && toks[i].isString) {
      i++;
    }
  }

  /// Skips a balanced ( ) [ ] { } group starting at the current open token.
  void skipGroup() {
    const pairs = {'(': ')', '[': ']', '{': '}'};
    final stack = <String>[];
    do {
      final t = next().text;
      if (pairs.containsKey(t)) stack.add(pairs[t]!);
      if (stack.isNotEmpty && t == stack.last) stack.removeLast();
    } while (stack.isNotEmpty && !done);
  }

  void skipDirectives() {
    while (peek == '@') {
      next();
      next();
      if (peek == '(') skipGroup();
    }
  }

  GqlType type() {
    if (eat('[')) {
      final inner = type();
      expect(']');
      return GqlType('LIST', nonNull: eat('!'), inner: inner);
    }
    final n = next().text;
    return GqlType(n, nonNull: eat('!'));
  }
}

Sdl parseSdl(String src) {
  final c = _Cur(src);
  final sdl = Sdl();
  while (!c.done) {
    c.skipStrings();
    if (c.done) break;
    final kw = c.next().text;
    switch (kw) {
      case 'extend':
        continue; // treat `extend type X` like `type X`
      case 'type' || 'interface' || 'input':
        final name = c.next().text;
        if (c.eat('implements')) {
          do {
            c.eat('&');
            c.next();
          } while (c.peek == '&' ||
              (c.peek != '{' && c.peek != '@' && !c.done));
        }
        c.skipDirectives();
        final fields = sdl.objects.putIfAbsent(name, () => []);
        if (c.eat('{')) {
          while (!c.done && c.peek != '}') {
            c.skipStrings();
            final fname = c.next().text;
            if (c.peek == '(') c.skipGroup();
            c.expect(':');
            final t = c.type();
            if (c.eat('=')) c.next(); // input default value (single token)
            c.skipDirectives();
            fields.add(GqlField(fname, t));
          }
          c.expect('}');
        }
      case 'enum':
        final name = c.next().text;
        sdl.enums.add(name);
        c.skipDirectives();
        if (c.peek == '{') c.skipGroup();
      case 'scalar':
        sdl.scalars.add(c.next().text);
        c.skipDirectives();
      case 'union':
        sdl.unions.add(c.next().text);
        c.skipDirectives();
        if (c.eat('=')) {
          c.eat('|');
          c.next();
          while (c.eat('|')) {
            c.next();
          }
        }
      case 'schema':
        c.skipDirectives();
        c.expect('{');
        while (!c.done && c.peek != '}') {
          final op = c.next().text;
          c.expect(':');
          sdl.roots[op] = c.next().text;
        }
        c.expect('}');
      case 'directive':
        // directive @name(args) on LOCATION | LOCATION
        while (!c.done && c.peek != 'on') {
          if (c.peek == '(') {
            c.skipGroup();
          } else {
            c.next();
          }
        }
        c.eat('on');
        c.eat('|');
        c.next();
        while (c.eat('|')) {
          c.next();
        }
      default:
        throw FormatException('GraphQL SDL: unexpected token "$kw"');
    }
  }
  return sdl;
}

// ------------------------------------------------------------- operations ---

class GqlVariable {
  GqlVariable(this.name, this.type, this.defaultLiteral);
  final String name;
  final GqlType type;
  final String? defaultLiteral;
}

class Selection {
  Selection(this.name, this.alias);
  final String name;
  final String? alias;
  final List<Selection> children = [];
  bool hasFragmentSpread = false;
  String get key => alias ?? name;
}

class GqlOperation {
  GqlOperation(this.kind, this.variables, this.root);
  final String kind; // query | mutation | subscription
  final List<GqlVariable> variables;
  final Selection root;
}

GqlOperation parseOperation(String doc) {
  final c = _Cur(doc);
  var kind = 'query';
  final vars = <GqlVariable>[];
  if (c.peek == 'query' || c.peek == 'mutation' || c.peek == 'subscription') {
    kind = c.next().text;
    if (c.peek != '(' && c.peek != '{' && c.peek != '@') {
      c.next(); // operation name
    }
    if (c.eat('(')) {
      while (!c.done && c.peek != ')') {
        c.expect(r'$');
        final n = c.next().text;
        c.expect(':');
        final t = c.type();
        String? def;
        if (c.eat('=')) {
          final start = c.toks[c.i].start;
          if (c.peek == '[' || c.peek == '{') {
            final from = c.i;
            c.skipGroup();
            def = doc.substring(start, c.toks[c.i - 1].end);
            assert(from < c.i);
          } else {
            def = doc.substring(start, c.next().end);
          }
        }
        c.skipDirectives();
        vars.add(GqlVariable(n, t, def));
      }
      c.expect(')');
    }
    c.skipDirectives();
  }
  final root = Selection('root', null);
  _selectionSet(c, root);
  if (kind == 'subscription') {
    throw const FormatException('GraphQL subscriptions are not supported.');
  }
  return GqlOperation(kind, vars, root);
}

void _selectionSet(_Cur c, Selection parent) {
  c.expect('{');
  while (!c.done && c.peek != '}') {
    if (c.eat('...')) {
      if (c.peek == 'on') {
        c.next();
        c.next(); // type condition
        c.skipDirectives();
        final tmp = Selection('inline', null);
        _selectionSet(c, tmp);
        parent.children.addAll(tmp.children);
      } else {
        c.next(); // fragment name
        c.skipDirectives();
        parent.hasFragmentSpread = true;
      }
      continue;
    }
    var name = c.next().text;
    String? alias;
    if (c.eat(':')) {
      alias = name;
      name = c.next().text;
    }
    if (c.peek == '(') c.skipGroup();
    c.skipDirectives();
    final sel = Selection(name, alias);
    if (c.peek == '{') _selectionSet(c, sel);
    parent.children.add(sel);
  }
  c.expect('}');
}

// -------------------------------------------------- SDL + selection → schema --

const _gqlScalars = {
  'Int': 'int',
  'Float': 'double',
  'String': 'String',
  'ID': 'String',
  'Boolean': 'bool',
};

String _scalarDart(String n, Sdl sdl) {
  if (_gqlScalars.containsKey(n)) return _gqlScalars[n]!;
  if (RegExp(r'date|time', caseSensitive: false).hasMatch(n)) return 'DateTime';
  if (sdl.enums.contains(n)) return 'String';
  if (sdl.scalars.contains(n)) return 'dynamic';
  return 'dynamic';
}

Object? _wrapNullable(Object? v) => v is String
    ? (v.endsWith('?') || v == 'dynamic' ? v : '$v?')
    : {'__nullable__': v};

/// Builds a flutter_api_gen `schema:` value for [sel] against SDL type [t].
Object? _schemaFor(
  GqlType t,
  Selection? sel,
  Sdl sdl,
  List<String> warnings,
  String ctx,
) {
  Object? core;
  if (t.isList) {
    core = [_schemaFor(t.inner!, sel, sdl, warnings, ctx)];
  } else if (sdl.objects.containsKey(t.name) && sel != null) {
    if (sel.hasFragmentSpread) {
      warnings.add(
        'graphql: $ctx uses a named fragment on ${t.name}; result typed as Map (inline the fields to get a model).',
      );
      core = 'Map';
    } else {
      final fields = sdl.objects[t.name]!;
      final m = <String, Object?>{};
      for (final child in sel.children) {
        if (child.name == '__typename') {
          m[child.key] = 'String';
          continue;
        }
        final f = fields.where((f) => f.name == child.name);
        if (f.isEmpty) {
          throw FormatException(
            'GraphQL: field "${child.name}" does not exist on type ${t.name} (in $ctx)',
          );
        }
        m[child.key] = _schemaFor(
          f.first.type,
          child,
          sdl,
          warnings,
          '$ctx.${child.key}',
        );
      }
      core = m;
    }
  } else if (sdl.unions.contains(t.name) || sdl.objects.containsKey(t.name)) {
    core = 'dynamic';
  } else {
    core = _scalarDart(t.name, sdl);
  }
  return t.nonNull ? core : _wrapNullable(core);
}

/// Response `data` schema for [op], typed from the SDL.
Object? responseSchema(
  GqlOperation op,
  Sdl sdl,
  String opName,
  List<String> warnings,
) {
  final rootName = sdl.roots[op.kind]!;
  final rootFields = sdl.objects[rootName];
  if (rootFields == null) {
    throw FormatException(
      'GraphQL: root type "$rootName" ($op.kind) not found in SDL',
    );
  }
  final m = <String, Object?>{};
  for (final child in op.root.children) {
    final f = rootFields.where((f) => f.name == child.name);
    if (f.isEmpty) {
      throw FormatException(
        'GraphQL: "${child.name}" is not a field of $rootName (in $opName)',
      );
    }
    m[child.key] = _schemaFor(
      f.first.type,
      child,
      sdl,
      warnings,
      '$opName.${child.key}',
    );
  }
  return m;
}

// ------------------------------------------------------------- Dart specs ---

String _varDart(GqlType t, Sdl? sdl) {
  if (t.isList) return 'List<${_varDart(t.inner!, sdl)}>';
  return switch (t.name) {
    'Int' => 'int',
    'Float' => 'double',
    'String' || 'ID' => 'String',
    'Boolean' => 'bool',
    _ =>
      (sdl?.enums.contains(t.name) ?? false)
          ? 'String'
          : 'Map<String, dynamic>',
  };
}

/// `data`, `res`… are local variables of the generated method.
String _varIdent(String name) {
  final id = dartIdent(name);
  return const {'data', 'res', 'body', 'errs'}.contains(id) ? '${id}Value' : id;
}

class GqlOpSpec {
  GqlOpSpec(
    this.name,
    this.kind,
    this.auth,
    this.document,
    this.variables,
    this.sdl,
  );
  final String name, kind, auth, document;
  final List<GqlVariable> variables;
  final Sdl? sdl;

  String get signature {
    if (variables.isEmpty) return '';
    final parts = <String>[];
    for (final v in variables) {
      final dt = _varDart(v.type, sdl);
      final id = _varIdent(v.name);
      if (v.type.nonNull && v.defaultLiteral == null) {
        parts.add('required $dt $id');
      } else if (v.defaultLiteral != null) {
        final lit = v.defaultLiteral!;
        final simple = RegExp(r'^(-?\d+(\.\d+)?|true|false)$').hasMatch(lit);
        final str = lit.startsWith('"')
            ? "'${lit.substring(1, lit.length - 1).replaceAll("'", r"\'")}'"
            : null;
        if ((simple || str != null) &&
            !dt.startsWith('List') &&
            !dt.startsWith('Map')) {
          parts.add('$dt $id = ${str ?? lit}');
        } else {
          parts.add('$dt? $id');
        }
      } else {
        parts.add('$dt? $id');
      }
    }
    return '{${parts.join(', ')}}';
  }

  String get variablesExpr {
    if (variables.isEmpty) return '<String, dynamic>{}';
    final parts = [
      for (final v in variables)
        '${(!v.type.nonNull && v.defaultLiteral == null) || (v.defaultLiteral != null && !RegExp(r'^(-?\d+(\.\d+)?|true|false|".*")$').hasMatch(v.defaultLiteral!)) ? 'if (${_varIdent(v.name)} != null) ' : ''}\'${v.name}\': ${_varIdent(v.name)}',
    ];
    return '{${parts.join(', ')}}';
  }
}
