import '../casing.dart';
import '../config.dart';

/// Converts an OpenAPI 3.x / Swagger 2.0 document into flutter_api_gen `endpoints:`.
///
/// Fully offline: `$ref`s are resolved inside the document, response schemas
/// become explicit `schema:` maps (so models are exact, not guessed).
Map<String, Json> importOpenApi(
  Json spec, {
  List<String> includeTags = const [],
  List<String> excludeOperations = const [],
  Map<String, String> authMap = const {},
  String? defaultAuth,
  Set<String> profiles = const {},
  required List<String> warnings,
}) {
  final isV2 = spec.containsKey('swagger');
  final out = <String, Json>{};
  final paths = (spec['paths'] as Map?)?.cast<String, Object?>() ?? {};
  final globalSecurity = spec['security'] as List?;
  final schemes = isV2
      ? ((spec['securityDefinitions'] as Map?) ?? {})
      : (((spec['components'] as Map?)?['securitySchemes'] as Map?) ?? {});

  final externalRefs = <String>{};
  Object? deref(Object? node) {
    var n = node;
    var guard = 0;
    while (n is Map && n[r'$ref'] is String && guard++ < 20) {
      final ref = n[r'$ref'] as String;
      if (!ref.startsWith('#/')) {
        if (externalRefs.add(ref)) {
          warnings.add(
            'openapi: external \$ref "$ref" is not followed, typed as dynamic (bundle the spec into one file).',
          );
        }
        return <String, Object?>{};
      }
      Object? cur = spec;
      for (final seg in ref.substring(2).split('/')) {
        cur = cur is Map
            ? cur[seg.replaceAll('~1', '/').replaceAll('~0', '~')]
            : null;
      }
      n = cur;
    }
    return n;
  }

  /// Resolves `$ref`, merges `allOf` (with sibling `properties`/`required`) and
  /// unwraps "X or null" unions, whichever way the spec spells them
  /// (`nullable`, `type: [X, null]`, `anyOf: [X, {type: null}]`).
  /// Every `$ref` followed is added to [refs].
  (Json?, bool) resolve(Object? raw, Set<String> refs, [int depth = 0]) {
    if (raw is Map && raw[r'$ref'] is String) refs.add(raw[r'$ref'] as String);
    final node = deref(raw);
    if (node is! Map || depth > 20) return (null, false);
    var s = node.cast<String, Object?>();
    var nullable = s['nullable'] == true || s['x-nullable'] == true;

    final type = s['type'];
    if (type is List) {
      final types = type.where((t) => t != 'null').toList();
      nullable = nullable || types.length < type.length;
      s = {...s, 'type': types.length == 1 ? types.single : null};
    }

    if (s['allOf'] is List) {
      final props = <String, Object?>{};
      final required = <Object?>{};
      Json? other; // allOf around a single enum/scalar/array
      for (final part in [
        ...s['allOf'] as List,
        {...s}..remove('allOf'),
      ]) {
        final (ps, _) = resolve(part, refs, depth + 1);
        if (ps == null) continue;
        if (ps['properties'] is Map) {
          props.addAll((ps['properties'] as Map).cast());
        } else if (ps['type'] != null ||
            ps['oneOf'] != null ||
            ps['anyOf'] != null) {
          other ??= ps;
        }
        required.addAll((ps['required'] as List?) ?? const []);
      }
      s = props.isEmpty
          ? {...?other}
          : {
              'type': 'object',
              'properties': props,
              'required': required.toList(),
            };
      return (s, nullable);
    }

    final union = s['oneOf'] ?? s['anyOf'];
    if (union is List) {
      final real = union
          .where((u) => !(u is Map && u['type'] == 'null'))
          .toList();
      nullable = nullable || real.length < union.length;
      if (real.length == 1) {
        final (only, n) = resolve(real.single, refs, depth + 1);
        return (only, nullable || n);
      }
    }
    return (s, nullable);
  }

  // ---- JSON-schema -> flutter_api_gen `schema:` value ----
  Object? convert(Object? raw, Set<String> stack, int depth) {
    if (depth > 8) return 'Map';
    if (raw is Map && stack.contains(raw[r'$ref'])) {
      return 'Map'; // recursive type
    }
    final refs = <String>{};
    final (s, nullable) = resolve(raw, refs);
    if (s == null) return 'dynamic';
    final nextStack = {...stack, ...refs};
    final type = s['type'];

    Object? result;
    if (s['oneOf'] != null || s['anyOf'] != null) {
      result = 'dynamic';
    } else if (type == 'object' || s['properties'] is Map) {
      final props = (s['properties'] as Map?) ?? {};
      if (props.isEmpty) {
        result = 'Map';
      } else {
        final required = {
          for (final r in (s['required'] as List?) ?? const []) '$r',
        };
        result = {
          for (final e in props.entries)
            '${e.key}': required.contains('${e.key}')
                ? convert(e.value, nextStack, depth + 1)
                : _nullable(convert(e.value, nextStack, depth + 1)),
        };
      }
    } else if (type == 'array') {
      result = [convert(s['items'], nextStack, depth + 1)];
    } else if (type == 'integer') {
      result = 'int';
    } else if (type == 'number') {
      result = 'double';
    } else if (type == 'boolean') {
      result = 'bool';
    } else if (type == 'string') {
      final f = s['format'];
      result = (f == 'date-time' || f == 'date') ? 'DateTime' : 'String';
    } else {
      result = 'dynamic';
    }
    return nullable ? _nullable(result) : result;
  }

  String paramType(Object? raw) {
    final (s, _) = resolve(raw, {});
    if (s == null) return 'String';
    switch (s['type']) {
      case 'integer':
        return 'int';
      case 'number':
        return 'double';
      case 'boolean':
        return 'bool';
      case 'file':
        return 'File';
      case 'array':
        final inner = paramType(s['items']);
        return 'List<$inner>';
      case 'object':
        return 'Map<String, dynamic>';
      case 'string':
        return s['format'] == 'binary' ? 'File' : 'String';
    }
    return 'String';
  }

  String authFor(Json op) {
    final sec = (op['security'] as List?) ?? globalSecurity;
    if (sec == null || sec.isEmpty) return 'guest';
    final first = sec.firstWhere(
      (e) => e is Map && e.isNotEmpty,
      orElse: () => null,
    );
    if (first == null) return 'guest'; // `security: [{}]` = explicitly public
    final scheme = (first as Map).keys.first.toString();
    if (authMap.containsKey(scheme)) return authMap[scheme]!;
    if (profiles.contains(scheme)) return scheme;
    final def = deref(schemes[scheme]);
    if (def is Map) {
      final type = def['type'];
      final httpScheme = '${def['scheme'] ?? ''}'.toLowerCase();
      String? pick;
      if (type == 'http' && httpScheme == 'bearer') pick = 'bearer';
      if ((type == 'http' && httpScheme == 'basic') || type == 'basic') {
        pick = 'basic';
      }
      if (type == 'apiKey') pick = 'api_key';
      if (type == 'oauth2') pick = 'bearer';
      if (pick != null && (profiles.isEmpty || profiles.contains(pick))) {
        return pick;
      }
    }
    return defaultAuth ?? 'bearer';
  }

  final used = <String>{};
  String unique(String n) {
    var name = n, i = 2;
    while (!used.add(name)) {
      name = '$n${i++}';
    }
    return name;
  }

  const methods = ['get', 'post', 'put', 'patch', 'delete'];
  for (final pe in paths.entries) {
    final pathItem = deref(pe.value);
    if (pathItem is! Map) continue;
    final sharedParams = (pathItem['parameters'] as List?) ?? const [];
    for (final m in methods) {
      final opRaw = pathItem[m];
      if (opRaw is! Map) continue;
      final op = opRaw.cast<String, Object?>();
      final tags = [for (final t in (op['tags'] as List?) ?? const []) '$t'];
      if (includeTags.isNotEmpty && !tags.any(includeTags.contains)) continue;
      final opId = op['operationId'] as String?;
      final name = unique(camel(opId ?? '$m ${pe.key}'));
      if (excludeOperations.contains(name) ||
          (opId != null && excludeOperations.contains(opId))) {
        continue;
      }

      final pathParams = <String, Object?>{};
      final query = <String, Object?>{};
      final body = <String, Object?>{};
      Object? bodySchema;

      final all = [
        ...sharedParams,
        ...((op['parameters'] as List?) ?? const []),
      ];
      for (final raw in all) {
        final prm = deref(raw);
        if (prm is! Map) continue;
        final where = prm['in'];
        final pn = '${prm['name']}';
        final type = paramType(isV2 ? prm : (prm['schema'] ?? prm));
        final req = prm['required'] == true;
        if (where == 'path') {
          pathParams[pn] = type;
        } else if (where == 'query') {
          query[pn] = req ? type : '$type?';
        } else if (where == 'formData') {
          body[pn] = req ? type : '$type?';
        } else if (where == 'body') {
          bodySchema = prm['schema'];
        } else if (where == 'header' &&
            req &&
            !const {
              'accept',
              'content-type',
              'authorization',
            }.contains(pn.toLowerCase())) {
          warnings.add(
            'openapi: $name needs the header "$pn", which is not generated; set it in client_config.global_headers or an auth profile.',
          );
        }
      }

      if (!isV2 && op['requestBody'] != null) {
        final rb = deref(op['requestBody']);
        final content = ((rb as Map?)?['content'] as Map?) ?? {};
        final media =
            _jsonMedia(content) ??
            content['multipart/form-data'] ??
            content['application/x-www-form-urlencoded'];
        if (media is Map) bodySchema = media['schema'];
      }
      if (bodySchema != null) {
        final (bs, _) = resolve(bodySchema, {});
        final props = bs?['properties'] as Map?;
        if (props == null) {
          warnings.add(
            'openapi: $name has a non-object request body; body skipped (add body_params manually).',
          );
        } else {
          final required = {
            for (final r in bs!['required'] as List? ?? const []) '$r',
          };
          props.forEach((k, v) {
            final t = paramType(v);
            body['$k'] = required.contains('$k') ? t : '$t?';
          });
        }
      }

      // response
      Object? respSchema;
      final responses =
          (op['responses'] as Map?)?.cast<String, Object?>() ?? {};
      const preferred = ['200', '201', '202', 'default'];
      final code = preferred.firstWhere(
        responses.containsKey,
        orElse: () => responses.keys.firstWhere(
          (k) => k.startsWith('2'),
          orElse: () => '',
        ),
      );
      if (code.isNotEmpty) {
        final r = deref(responses[code]);
        if (r is Map) {
          respSchema = isV2
              ? r['schema']
              : (_jsonMedia(r['content'] as Map? ?? {}) as Map?)?['schema'];
        }
      }

      out[name] = {
        'path': pe.key,
        'method': m.toUpperCase(),
        'auth': authFor(op),
        if (pathParams.isNotEmpty) 'path_params': pathParams,
        if (query.isNotEmpty) 'query_params': query,
        if (body.isNotEmpty) 'body_params': body,
        if (respSchema != null) 'schema': convert(respSchema, {}, 0),
      };
    }
  }
  if (out.isEmpty) {
    warnings.add(
      'openapi: no operations imported (check include_tags / paths).',
    );
  }
  return out;
}

/// The JSON entry of an OpenAPI `content` map: also matches
/// `application/json; charset=utf-8`, `application/hal+json` and `*/*`.
Object? _jsonMedia(Map content) {
  final json = RegExp(r'^application/([\w.-]+\+)?json\b', caseSensitive: false);
  return content['application/json'] ??
      content.entries
          .where((e) => json.hasMatch('${e.key}'))
          .firstOrNull
          ?.value ??
      content['*/*'];
}

Object? _nullable(Object? v) {
  if (v is String) return v.endsWith('?') ? v : '$v?';
  return {'__nullable__': v};
}
