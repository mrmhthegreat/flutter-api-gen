import 'dart:convert';

import '../casing.dart';
import '../config.dart';

/// Converts a Postman Collection v2.1 into flutter_api_gen `endpoints:`.
/// Request bodies and saved example responses are turned into typed params /
/// `mock_response`. `{{var}}` in paths resolve from the environment file.
Map<String, Json> importPostman(
  Json collection, {
  Json? environment,
  String? defaultAuth,
  Set<String> profiles = const {},
  Set<String> existing = const {},
  required List<String> warnings,
}) {
  final env = <String, String>{
    for (final v in (environment?['values'] as List?) ?? const [])
      if (v is Map && v['enabled'] != false) '${v['key']}': '${v['value']}',
    for (final v in (collection['variable'] as List?) ?? const [])
      if (v is Map) '${v['key']}': '${v['value']}',
  };
  String sub(String s) =>
      s.replaceAllMapped(RegExp(r'\{\{(\w+)\}\}'), (m) => env[m[1]] ?? m[0]!);

  final out = <String, Json>{};
  final used = {...existing};
  String unique(String n) {
    var name = n, i = 2;
    while (!used.add(name)) {
      name = '$n${i++}';
    }
    return name;
  }

  String? authType(Object? a) {
    if (a is! Map) return null;
    switch (a['type']) {
      case 'bearer':
        return 'bearer';
      case 'basic':
        return 'basic';
      case 'apikey':
        return 'api_key';
      case 'noauth':
        return 'guest';
    }
    return null;
  }

  String pick(String? t) {
    if (t == null) return defaultAuth ?? 'bearer';
    if (t == 'guest' || profiles.isEmpty || profiles.contains(t)) return t;
    return defaultAuth ?? 'bearer';
  }

  String typeOf(Object? v) {
    if (v is bool) return 'bool';
    if (v is int) return 'int';
    if (v is double) return 'double';
    if (v is List) {
      return v.isEmpty ? 'List<dynamic>' : 'List<${typeOf(v.first)}>';
    }
    if (v is Map) return 'Map<String, dynamic>';
    return 'String';
  }

  Object? tryJson(String? s) {
    if (s == null || s.trim().isEmpty) return null;
    try {
      return jsonDecode(s);
    } catch (_) {
      return null;
    }
  }

  void walk(List items, String? inherited) {
    for (final it in items) {
      if (it is! Map) continue;
      final folderAuth = authType(it['auth']) ?? inherited;
      if (it['item'] is List) {
        walk(it['item'] as List, folderAuth);
        continue;
      }
      final req = it['request'];
      if (req is! Map) continue;
      final name = unique(camel('${it['name']}'));
      final method = '${req['method'] ?? 'GET'}'.toUpperCase();
      if (!{'GET', 'POST', 'PUT', 'PATCH', 'DELETE'}.contains(method)) {
        warnings.add(
          'postman: $name uses unsupported method $method, skipped.',
        );
        continue;
      }

      final url = req['url'];
      var path = '/';
      final pathParams = <String, Object?>{};
      final query = <String, Object?>{};
      if (url is Map) {
        final segs = [
          for (final s in (url['path'] as List?) ?? const []) sub('$s'),
        ];
        final vars = {
          for (final v in (url['variable'] as List?) ?? const [])
            if (v is Map) '${v['key']}': '${v['value']}',
        };
        path =
            '/${segs.map((s) {
              if (s.startsWith(':')) {
                final k = s.substring(1);
                pathParams[k] = RegExp(r'^\d+$').hasMatch(vars[k] ?? '') ? 'int' : 'String';
                return '{$k}';
              }
              return s;
            }).join('/')}';
        for (final q in (url['query'] as List?) ?? const []) {
          if (q is Map && q['disabled'] != true && q['key'] != null) {
            final v = '${q['value'] ?? ''}';
            query['${q['key']}'] =
                '${RegExp(r'^-?\d+$').hasMatch(v) ? 'int' : 'String'}?';
          }
        }
      } else if (url is String) {
        var raw = sub(url).replaceFirst(RegExp(r'^(https?://)?[^/]*'), '');
        raw = raw.split('?').first;
        path = raw.isEmpty
            ? '/'
            : raw.replaceAllMapped(RegExp(r':(\w+)'), (m) {
                pathParams[m[1]!] = 'String';
                return '{${m[1]}}';
              });
      }
      if (path.contains('{{')) {
        warnings.add(
          'postman: $name path "$path" has unresolved {{variables}}; provide an environment file.',
        );
      }

      final body = <String, Object?>{};
      final b = req['body'];
      if (b is Map) {
        final mode = b['mode'];
        if (mode == 'raw') {
          final j = tryJson('${b['raw']}');
          if (j is Map) {
            j.forEach((k, v) => body['$k'] = typeOf(v));
          } else if (b['raw'] != null && '${b['raw']}'.trim().isNotEmpty) {
            warnings.add(
              'postman: $name has a non-object raw body; body skipped.',
            );
          }
        } else if (mode == 'formdata' || mode == 'urlencoded') {
          for (final f in (b[mode] as List?) ?? const []) {
            if (f is Map && f['disabled'] != true) {
              body['${f['key']}'] = f['type'] == 'file' ? 'File' : 'String';
            }
          }
        }
      }

      Object? mock;
      final resp = it['response'];
      if (resp is List && resp.isNotEmpty && resp.first is Map) {
        mock = tryJson('${(resp.first as Map)['body']}');
      }

      out[name] = {
        'path': path,
        'method': method,
        'auth': pick(authType(req['auth']) ?? folderAuth),
        if (pathParams.isNotEmpty) 'path_params': pathParams,
        if (query.isNotEmpty) 'query_params': query,
        if (body.isNotEmpty) 'body_params': body,
        if (mock != null) 'mock_response': mock,
      };
    }
  }

  walk((collection['item'] as List?) ?? const [], authType(collection['auth']));
  if (out.isEmpty) warnings.add('postman: no requests imported.');
  return out;
}
