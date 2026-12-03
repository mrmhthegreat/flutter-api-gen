import 'casing.dart';
import 'config.dart';
import 'schema.dart';

class Param {
  Param(this.key, String raw)
    : nullable = raw.trim().endsWith('?'),
      type = raw.trim().replaceAll('?', ''),
      name = dartIdent(key);
  final String key, type, name;
  final bool nullable;
  bool get isFile => type == 'File';
  String get dartType => nullable ? '$type?' : type;
}

Map<String, Param> _params(Object? m) => {
  for (final e in ((m as Map?) ?? {}).entries)
    e.key.toString(): Param(e.key.toString(), '${e.value}'),
};

/// One endpoint, pre-computed into plain strings so templates stay declarative.
class EndpointSpec {
  EndpointSpec(this.name, Json def, SchemaBuilder sb) {
    method = ((def['method'] ?? 'GET') as String).toUpperCase();
    auth = (def['auth'] ?? 'guest') as String;
    final rawPath = def['path'] as String;
    path =
        "'${rawPath.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) => '\${${dartIdent(m[1]!)}}')}'";
    pathParams = _params(def['path_params']);
    query = _params(def['query_params']);
    body = _params(def['body_params']);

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
      : '{${query.values.map((p) => '${p.nullable ? 'if (${p.name} != null) ' : ''}\'${p.key}\': ${p.name}').join(', ')}}';

  String get bodyExpr {
    if (body.isEmpty) return '';
    String entry(Param p) {
      final v = p.isFile
          ? 'await MultipartFile.fromFile(${p.name}.path)'
          : p.name;
      return '${p.nullable ? 'if (${p.name} != null) ' : ''}\'${p.key}\': $v';
    }

    final map = '{${body.values.map(entry).join(', ')}}';
    return hasFile ? 'FormData.fromMap($map)' : map;
  }

  Json toMap() => {
    'name': camel(name),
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
