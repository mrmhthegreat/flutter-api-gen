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
    final t = _infer(value, rootName, null);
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

  Ty _infer(Object? v, String hint, bool? _) {
    if (v == null) return Ty(Kind.dyn, 'dynamic');
    if (v is bool) return Ty(Kind.prim, 'bool');
    if (v is int) return Ty(Kind.num_, 'int');
    if (v is double) return Ty(Kind.num_, 'double');
    if (v is String) {
      return _iso.hasMatch(v) && v.length > 9
          ? Ty(Kind.date, 'DateTime')
          : Ty(Kind.prim, 'String');
    }
    if (v is List) {
      final e = v.isEmpty
          ? Ty(Kind.dyn, 'dynamic')
          : _infer(v.first, '${hint}Item', null);
      return Ty(Kind.list, 'List<${e.dart}>', inner: e);
    }
    if (v is Map) {
      final name = pascal(hint);
      final fields = <FieldSpec>[];
      v.forEach((k, val) {
        final key = k.toString();
        final t = _infer(val, '$name${pascal(key)}', null);
        final nullable = nullableByDefault || val == null;
        fields.add(_field(key, t, nullable));
      });
      models[name] = ModelSpec(name, fields);
      return Ty(Kind.model, name);
    }
    return Ty(Kind.dyn, 'dynamic');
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
      s.forEach((k, val) {
        final key = k.toString();
        final (t, n) = _schemaTy(val, '$name${pascal(key)}');
        fields.add(_field(key, t, n));
      });
      models[name] = ModelSpec(name, fields);
      return (Ty(Kind.model, name), false);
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

  FieldSpec _field(String key, Ty t, bool nullable) {
    final name = dartIdent(key, convert: snakeToCamel);
    final access = "json['$key']";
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
