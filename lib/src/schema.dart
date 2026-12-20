import 'casing.dart';
import 'config.dart';

enum Kind { prim, num_, date, model, list, dyn }

class Ty {
  Ty(this.kind, this.dart, {this.inner});
  final Kind kind;
  final String dart; // Dart type without trailing '?'
  final Ty? inner; // element type for lists
}

class FieldSpec {
  FieldSpec(
    this.jsonKey,
    this.name,
    this.ty,
    this.nullable,
    this.fromJson,
    this.toJson,
  );
  final String jsonKey, name, fromJson, toJson;
  final Ty ty;
  final bool nullable;
  String get type => ty.dart;

  Json toMap() => {
    'jsonKey': jsonKey,
    'name': name,
    'type': ty.dart,
    'isList': ty.kind == Kind.list,
    'nullable': nullable && ty.kind != Kind.dyn,
    'fromJson': fromJson,
    'toJson': toJson,
  };
}

class ModelSpec {
  ModelSpec(this.name, this.fields);
  final String name;

  bool sameShapeAs(ModelSpec o) =>
      fields.length == o.fields.length &&
      Iterable<int>.generate(fields.length).every(
        (i) =>
            fields[i].jsonKey == o.fields[i].jsonKey &&
            fields[i].type == o.fields[i].type &&
            fields[i].nullable == o.fields[i].nullable,
      );

  final List<FieldSpec> fields;
  Json toMap() => {
    'name': name,
    'fields': fields.map((f) => f.toMap()).toList(),
  };
}

/// Result of resolving an endpoint response.
class RootInfo {
  RootInfo(this.dartType, this.parseExpr, {this.ty});
  final String dartType; // 'void' when there is no response
  final String parseExpr;
  final Ty? ty; // structural type (null when there is no response)
  bool get hasResponse => dartType != 'void';
}

/// Builds model classes deterministically from a `mock_response` example or an
/// explicit `schema:` map. Never touches the network.
class SchemaBuilder {
  SchemaBuilder({this.snakeToCamel = true, this.nullableByDefault = false});

  final bool snakeToCamel;
  final bool nullableByDefault;
  final Map<String, ModelSpec> models = {};

  static final _iso = RegExp(
    r'^\d{4}-\d{2}-\d{2}([T ]\d{2}:\d{2}(:\d{2})?(\.\d+)?(Z|[+-]\d{2}:?\d{2})?)?$',
  );

  RootInfo fromMock(
    String rootName,
    Object? value, {
    String access = 'res.data',
  }) {
    final (t, _) = _infer([value], rootName);
    return RootInfo(t.dart, _from(t, access, false), ty: t);
  }

  RootInfo fromSchema(
    String rootName,
    Object? schema, {
    String access = 'res.data',
  }) {
    final (t, nullable) = _schemaTy(schema, rootName);
    return RootInfo(
      nullable ? '${t.dart}?' : t.dart,
      _from(t, access, nullable),
      ty: t,
    );
  }

  /// Follows a dotted JSON key path (`data.items`) through model fields.
  Ty? resolvePath(Ty? root, String? path) {
    var t = root;
    if (path == null || path.isEmpty) return t;
    for (final seg in path.split('.')) {
      if (t == null || t.kind != Kind.model) return null;
      final f = models[t.dart]?.fields.where((f) => f.jsonKey == seg);
      if (f == null || f.isEmpty) return null;
      t = f.first.ty;
    }
    return t;
  }

  /// Fields of the model reached by [path] (an object, or the element of a list).
  List<FieldSpec>? fieldsAt(
    Ty? root,
    String? path, {
    bool listElement = false,
  }) {
    var t = resolvePath(root, path);
    if (t == null) return null;
    if (listElement) {
      if (t.kind != Kind.list || t.inner == null) return null;
      t = t.inner;
    }
    return t!.kind == Kind.model ? models[t.dart]?.fields : null;
  }

  // ---------- inference from example values ----------

  /// Infers one type from every example of the same value. List elements are
  /// looked at together, so a key missing from (or null in) some of them
  /// becomes nullable and `[1, 2.5]` is a `List<double>`.
  (Ty, bool) _infer(List<Object?> samples, String hint) {
    final vs = samples.where((v) => v != null).toList();
    final nullable = vs.length < samples.length;
    final dyn = Ty(Kind.dyn, 'dynamic');
    if (vs.isEmpty) return (dyn, nullable);

    if (vs.every((v) => v is Map)) {
      final name = pascal(hint);
      final keys = {for (final v in vs) ...(v! as Map).keys.map((k) => '$k')};
      final fields = <FieldSpec>[];
      final used = <String>{};
      for (final key in keys) {
        final having = [
          for (final v in vs)
            if ((v! as Map).containsKey(key)) (v as Map)[key],
        ];
        final (t, n) = _infer(having, '$name${pascal(key)}');
        final optional = n || having.length < vs.length;
        fields.add(_field(key, t, nullableByDefault || optional, used));
      }
      return (_model(name, fields), nullable);
    }
    if (vs.every((v) => v is List)) {
      final all = [for (final v in vs) ...(v! as List)];
      final (e, elementNullable) = _infer(all, '${hint}Item');
      final el = elementNullable ? dyn : e;
      return (Ty(Kind.list, 'List<${el.dart}>', inner: el), nullable);
    }
    if (vs.every((v) => v is bool)) return (Ty(Kind.prim, 'bool'), nullable);
    if (vs.every((v) => v is int)) return (Ty(Kind.num_, 'int'), nullable);
    if (vs.every((v) => v is num)) return (Ty(Kind.num_, 'double'), nullable);
    if (vs.every((v) => v is String)) {
      final date = vs.every(
        (v) => _iso.hasMatch(v! as String) && (v as String).length > 9,
      );
      return (
        date ? Ty(Kind.date, 'DateTime') : Ty(Kind.prim, 'String'),
        nullable,
      );
    }
    return (dyn, nullable); // mixed types
  }

  /// Registers a class. An object without fields is a plain map, and two
  /// different shapes that map to one name get distinct classes.
  Ty _model(String name, List<FieldSpec> fields) {
    if (fields.isEmpty) return Ty(Kind.prim, 'Map<String, dynamic>');
    var spec = ModelSpec(name, fields);
    for (var i = 2; ; i++) {
      final existing = models[spec.name];
      if (existing == null || existing.sameShapeAs(spec)) break;
      spec = ModelSpec('$name$i', fields);
    }
    models[spec.name] = spec;
    return Ty(Kind.model, spec.name);
  }

  // ---------- explicit schema ("String?", "List<int>", nested maps) ----------

  (Ty, bool) _schemaTy(Object? s, String hint) {
    if (s is String) {
      var str = s.trim();
      final nullable = str.endsWith('?');
      if (nullable) str = str.substring(0, str.length - 1);
      return (_parseType(str), nullable);
    }
    if (s is List) {
      final (e, _) = s.isEmpty
          ? (Ty(Kind.dyn, 'dynamic'), false)
          : _schemaTy(s.first, '${hint}Item');
      return (Ty(Kind.list, 'List<${e.dart}>', inner: e), false);
    }
    if (s is Map && s.length == 1 && s.containsKey('__nullable__')) {
      final (t, _) = _schemaTy(s['__nullable__'], hint);
      return (t, true);
    }
    if (s is Map) {
      final name = pascal(hint);
      final fields = <FieldSpec>[];
      final used = <String>{};
      s.forEach((k, val) {
        final key = k.toString();
        final (t, n) = _schemaTy(val, '$name${pascal(key)}');
        fields.add(_field(key, t, n, used));
      });
      return (_model(name, fields), false);
    }
    return (Ty(Kind.dyn, 'dynamic'), false);
  }

  Ty _parseType(String t) {
    final m = RegExp(r'^List<(.+)>$').firstMatch(t);
    if (m != null) {
      final e = _parseType(m[1]!);
      return Ty(Kind.list, 'List<${e.dart}>', inner: e);
    }
    return switch (t) {
      'int' || 'double' || 'num' => Ty(Kind.num_, t),
      'bool' || 'String' => Ty(Kind.prim, t),
      'DateTime' => Ty(Kind.date, 'DateTime'),
      'Map' => Ty(Kind.prim, 'Map<String, dynamic>'),
      _ => Ty(Kind.dyn, 'dynamic'),
    };
  }

  // ---------- code expressions ----------

  /// Members every generated class already has.
  static const _members = {
    'hashCode',
    'runtimeType',
    'toString',
    'noSuchMethod',
    'toJson',
    'fromJson',
  };

  FieldSpec _field(String key, Ty t, bool nullable, Set<String> used) {
    var name = dartIdent(key, convert: snakeToCamel);
    if (_members.contains(name)) name = '${name}Value';
    name = uniqueName(name, used);
    final access = "json['${escapeDart(key)}']";
    return FieldSpec(
      key,
      name,
      t,
      nullable,
      _from(t, access, nullable && t.kind != Kind.dyn),
      _to(t, name, nullable),
    );
  }

  String _core(Ty t, String a) => switch (t.kind) {
    Kind.dyn => a,
    Kind.date => 'DateTime.parse($a as String)',
    Kind.model => '${t.dart}.fromJson($a as Map<String, dynamic>)',
    Kind.list => '($a as List).map((e) => ${_core(t.inner!, 'e')}).toList()',
    Kind.num_ when t.dart == 'double' => '($a as num).toDouble()',
    Kind.num_ when t.dart == 'num' => '$a as num',
    _ => '$a as ${t.dart}',
  };

  String _from(Ty t, String a, bool nullable) =>
      nullable ? '$a == null ? null : ${_core(t, a)}' : _core(t, a);

  String _to(Ty t, String a, bool nullable) {
    final q = nullable ? '?' : '';
    return switch (t.kind) {
      Kind.model => '$a$q.toJson()',
      Kind.date => '$a$q.toIso8601String()',
      Kind.list => switch (t.inner!.kind) {
        Kind.model => '$a$q.map((e) => e.toJson()).toList()',
        Kind.date => '$a$q.map((e) => e.toIso8601String()).toList()',
        _ => a,
      },
      _ => a,
    };
  }
}
