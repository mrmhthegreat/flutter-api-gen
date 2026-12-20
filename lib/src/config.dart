import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:yaml/yaml.dart';

import 'sources/openapi.dart';
import 'sources/postman.dart';

class ConfigException implements Exception {
  ConfigException(this.errors, [this.warnings = const []]);
  final List<String> errors;
  final List<String> warnings;
  @override
  String toString() => [
    for (final e in errors) '  ✗ $e',
    for (final w in warnings) '  ! $w',
  ].join('\n');
}

typedef Json = Map<String, Object?>;

Object? plain(Object? n) {
  if (n is YamlMap || n is Map) {
    return {
      for (final e in (n as Map).entries) e.key.toString(): plain(e.value),
    };
  }
  if (n is YamlList || n is List) return (n as List).map(plain).toList();
  return n;
}

/// Recursively merges [over] onto [base]. Maps merge, everything else replaces.
Json deepMerge(Json base, Json over) {
  final out = Json.of(base);
  over.forEach((k, v) {
    final b = out[k];
    out[k] = (b is Map && v is Map)
        ? deepMerge(b.cast<String, Object?>(), v.cast<String, Object?>())
        : v;
  });
  return out;
}

/// Loads a YAML or JSON document from a local path or http(s) URL.
Future<Object?> loadDocument(String source, String baseDir) async {
  String text;
  if (RegExp(r'^https?://').hasMatch(source)) {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final req = await client.getUrl(Uri.parse(source));
      final res = await req.close();
      if (res.statusCode != 200) {
        throw ConfigException(['GET $source returned HTTP ${res.statusCode}']);
      }
      text = await utf8.decodeStream(res);
    } on SocketException catch (e) {
      throw ConfigException(['Cannot fetch $source: ${e.message}']);
    } finally {
      client.close();
    }
  } else {
    final f = File(p.isAbsolute(source) ? source : p.join(baseDir, source));
    if (!f.existsSync()) throw ConfigException(['File not found: ${f.path}']);
    text = f.readAsStringSync();
  }
  try {
    return plain(loadYaml(text)); // YAML is a superset of JSON
  } on YamlException catch (e) {
    throw ConfigException(['Invalid YAML/JSON in $source: ${e.message}']);
  }
}

/// Thin typed wrapper around the raw YAML map.
///
/// `${VAR}` strings are NOT resolved at generation time. They are emitted as
/// runtime `dotenv.env['VAR']` lookups, so secrets never land in source files.
class AppConfig {
  AppConfig(this.raw, {this.path = 'app.yaml'});

  factory AppConfig.load(String file) {
    final f = File(file);
    if (!f.existsSync()) throw ConfigException(['Config not found: $file']);
    try {
      final doc = loadYaml(f.readAsStringSync());
      if (doc is! YamlMap) {
        throw ConfigException(['Root of $file must be a map']);
      }
      return AppConfig(plain(doc)! as Json, path: file);
    } on YamlException catch (e) {
      throw ConfigException(['Invalid YAML in $file: ${e.message}']);
    }
  }

  final Json raw;
  final String path;
  Json? _resolved;

  bool get isResolved => _resolved != null;

  /// Warnings produced while importing OpenAPI/Postman sources.
  final List<String> sourceWarnings = [];

  Json section(String key) {
    final v = raw[key];
    if (v == null) return {};
    if (v is! Map) {
      throw ConfigException(['$key: must be a map (key: value), got: $v']);
    }
    return v.cast<String, Object?>();
  }

  List<Object?> list(String key) => (raw[key] as List?) ?? const [];

  Json get project => section('project');
  Json get generation => section('generation');
  Json get modelOptions => section('model_options');
  Json get clientConfig => section('client_config');
  Json get authFlow => section('auth_flow');
  Json get authProfiles => section('auth_profiles');
  Json get errorHandling => section('error_handling');
  Json get apiSources => section('api_sources');
  Json get graphql => section('graphql');
  Json get uiConfig => section('ui_config');
  Json get pagination => section('pagination');

  /// Manual `endpoints:` merged over anything imported by [resolveSources].
  Json get endpoints => _resolved ?? section('endpoints');

  String get name => (raw['name'] ?? 'app_api') as String;
  String get outputDir => (raw['output_dir'] ?? 'lib/generated') as String;
  String get stateManagement =>
      (project['state_management'] ?? 'riverpod') as String;
  String get localStorage =>
      (project['local_storage'] ?? 'secure_storage') as String;
  String? get templatesDir => project['templates_dir'] as String?;

  /// `getx` state management forces getx routing.
  String get routing => stateManagement == 'getx'
      ? 'getx'
      : (project['routing'] ?? 'go_router') as String;

  String get baseDir => p.dirname(path);

  bool flag(Json s, String k, bool d) => (s[k] as bool?) ?? d;

  String _required(Json section, String path, String key) {
    final v = section[key];
    if (v is String && v.isNotEmpty) return v;
    throw ConfigException(['$path.$key is required (a file path or URL).']);
  }

  /// Imports `api_sources` (OpenAPI / Postman) and merges `endpoints:` over them.
  /// Manual entries win key-by-key; `enabled: false` drops an imported endpoint.
  Future<void> resolveSources() async {
    final imported = <String, Json>{};
    final src = apiSources;
    final profileNames = authProfiles.keys.toSet();

    final oa = (src['openapi'] as Map?)?.cast<String, Object?>();
    if (oa != null && oa['enabled'] == true) {
      final spec = await loadDocument(
        _required(oa, 'api_sources.openapi', 'source'),
        baseDir,
      );
      if (spec is! Map) {
        throw ConfigException(['api_sources.openapi.source is not an object']);
      }
      imported.addAll(
        importOpenApi(
          spec.cast<String, Object?>(),
          includeTags: [
            for (final t in (oa['include_tags'] as List?) ?? const []) '$t',
          ],
          excludeOperations: [
            for (final t in (oa['exclude_operations'] as List?) ?? const [])
              '$t',
          ],
          authMap: {
            for (final e in ((oa['auth_map'] as Map?) ?? {}).entries)
              '${e.key}': '${e.value}',
          },
          defaultAuth: oa['default_auth'] as String?,
          profiles: profileNames,
          warnings: sourceWarnings,
        ),
      );
    }

    final pm = (src['postman'] as Map?)?.cast<String, Object?>();
    if (pm != null && pm['enabled'] == true) {
      final col = await loadDocument(
        _required(pm, 'api_sources.postman', 'collection'),
        baseDir,
      );
      Object? env;
      if (pm['environment'] != null) {
        env = await loadDocument(pm['environment'] as String, baseDir);
      }
      imported.addAll(
        importPostman(
          (col as Map).cast<String, Object?>(),
          environment: env is Map ? env.cast<String, Object?>() : null,
          defaultAuth: pm['default_auth'] as String?,
          profiles: profileNames,
          existing: imported.keys.toSet(),
          warnings: sourceWarnings,
        ),
      );
    }

    final merged = <String, Json>{...imported};
    section('endpoints').forEach((name, def) {
      if (def != null && def is! Map) {
        throw ConfigException(['endpoints.$name must be a map, got: $def']);
      }
      final d = (def as Map?)?.cast<String, Object?>() ?? {};
      if (d['enabled'] == false) {
        merged.remove(name);
        return;
      }
      final base = merged[name];
      merged[name] = base == null ? d : deepMerge(base, d);
    });
    _resolved = merged;
  }
}
