import 'casing.dart';
import 'config.dart';
import 'schema.dart';

class Param {
  Param(this.key, String raw, {String? name})
    : nullable = raw.trim().endsWith('?'),
      type = raw.trim().replaceAll('?', ''),
      name = name ?? dartIdent(key);
  final String key, type, name;
  final bool nullable;
  bool get isFile => type == 'File' || type == 'List<File>';

  /// Expression that puts this parameter into a query string or JSON body.
  String get valueExpr => switch (type) {
    'File' => 'await MultipartFile.fromFile($name.path)',
    'List<File>' =>
      '[for (final f in $name) await MultipartFile.fromFile(f.path)]',
    'DateTime' => '$name.toIso8601String()',
    'List<DateTime>' => '[for (final d in $name) d.toIso8601String()]',
    _ => name,
  };

  /// Same, interpolated into a URL path (percent-encoded when it is text).
  String get pathExpr => switch (type) {
    'int' || 'double' || 'bool' => '\${$name}',
    'String' => '\${Uri.encodeComponent($name)}',
    'DateTime' => '\${Uri.encodeComponent($name.toIso8601String())}',
    _ => "\${Uri.encodeComponent('\$$name')}",
  };
  String get dartType => nullable ? '$type?' : type;
}

/// `{name}` placeholders in an endpoint path; names may contain dashes or dots.
final pathParamRe = RegExp(r'\{([^{}]+)\}');

/// [used] is shared by path, query and body so the generated method never
/// declares the same argument twice (`PUT /users/{id}` with an `id` in the
/// body -> `id` and `bodyId`).
Map<String, Param> _params(Object? m, Set<String> used, String prefix) {
  final out = <String, Param>{};
  for (final e in ((m as Map?) ?? {}).entries) {
    final key = '${e.key}';
    var name = dartIdent(key);
    if (used.contains(name)) name = dartIdent('$prefix $key');
    out[key] = Param(key, '${e.value}', name: uniqueName(name, used));
  }
  return out;
}

/// One endpoint, pre-computed into plain strings so templates stay declarative.
class EndpointSpec {
  EndpointSpec(this.name, Json def, SchemaBuilder sb) {
    method = ((def['method'] ?? 'GET') as String).toUpperCase();
    auth = (def['auth'] ?? 'guest') as String;
    final rawPath = def['path'] as String;
    // `res` is a local variable of every generated method.
    final used = {'res'};
    pathParams = _params(def['path_params'], used, 'path');
    query = _params(def['query_params'], used, 'query');
    body = _params(def['body_params'], used, 'body');
    path =
        "'${rawPath.splitMapJoin(pathParamRe, onMatch: (m) => pathParams[m[1]]!.pathExpr, onNonMatch: escapeDart)}'";

    final root = pascal('${name}Response');
    if (def.containsKey('schema')) {
      response = sb.fromSchema(root, def['schema']);
    } else if (def.containsKey('mock_response')) {
      response = sb.fromMock(root, def['mock_response']);
    } else {
      response = RootInfo('void', '');
    }
  }

  final String name;
  late final String method, auth, path;
  late final Map<String, Param> pathParams, query, body;
  late final RootInfo response;

  bool get hasFile => body.values.any((p) => p.isFile);

  String get signature {
    final all = [...pathParams.values, ...query.values, ...body.values];
    if (all.isEmpty) return '';
    return '{${all.map((p) => '${p.nullable ? '' : 'required '}${p.dartType} ${p.name}').join(', ')}}';
  }

  String get queryExpr => query.isEmpty
      ? ''
      : '{${query.values.map((p) => '${p.nullable ? 'if (${p.name} != null) ' : ''}\'${escapeDart(p.key)}\': ${p.valueExpr}').join(', ')}}';

  String get bodyExpr {
    if (body.isEmpty) return '';
    String entry(Param p) =>
        '${p.nullable ? 'if (${p.name} != null) ' : ''}\'${escapeDart(p.key)}\': ${p.valueExpr}';

    final map = '{${body.values.map(entry).join(', ')}}';
    return hasFile ? 'FormData.fromMap($map)' : map;
  }

  Json toMap() => {
    'name': dartIdent(name),
    'method': method,
    'auth': auth,
    'path': path,
    'signature': signature,
    'callArgs': [
      ...pathParams.values,
      ...query.values,
      ...body.values,
    ].map((p) => '${p.name}: ${p.name}').join(', '),
    'query': queryExpr,
    'body': bodyExpr,
    'returnType': response.dartType,
    'hasResponse': response.hasResponse,
    'parse': response.parseExpr,
    'firstBodyParam': body.isEmpty ? null : body.values.first.name,
  };
}
