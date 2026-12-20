import 'dart:io';

import 'package:path/path.dart' as p;

import 'casing.dart';
import 'config.dart';
import 'endpoints.dart';
import 'issues.dart';
import 'schema.dart';
import 'sources/graphql.dart';
import 'ui/screens.dart';

class GqlOpBuilt {
  GqlOpBuilt(this.spec, this.response);
  final GqlOpSpec spec;
  final RootInfo response;

  Json toMap() => {
    'name': dartIdent(spec.name),
    'kind': spec.kind,
    'auth': spec.auth,
    'signature': spec.signature,
    'variables': spec.variablesExpr,
    'document': spec.document.replaceAll("'''", r"\'\'\'"),
    'returnType': response.dartType,
    'parse': response.parseExpr,
  };
}

/// All specs derived from the config. Built once, used by validation + templates.
class Project {
  Project(this.config, this.issues)
    : sb = SchemaBuilder(
        snakeToCamel: config.flag(
          config.modelOptions,
          'snake_case_to_camel',
          true,
        ),
        nullableByDefault: config.flag(
          config.modelOptions,
          'nullable_by_default',
          false,
        ),
      );
  final AppConfig config;
  final Issues issues;
  final SchemaBuilder sb;
  final Map<String, EndpointSpec> endpoints = {};
  final List<GqlOpBuilt> gqlOps = [];
  final List<ScreenSpec> screens = [];

  bool get graphqlOn => config.graphql['enabled'] == true && gqlOps.isNotEmpty;
  bool get authOn => config.flag(config.authFlow, 'enabled', false);
  bool get screensOn =>
      config.flag(config.generation, 'generate_screens', false) &&
      screens.isNotEmpty;

  static Project build(AppConfig c, Issues issues) {
    final prj = Project(c, issues);
    prj._endpoints();
    prj._graphql();
    prj._screens();
    return prj;
  }

  void _endpoints() {
    for (final e in config.endpoints.entries) {
      try {
        endpoints[e.key] = EndpointSpec(e.key, (e.value as Map).cast(), sb);
      } on FormatException catch (x) {
        issues.err('endpoints.${e.key}: ${x.message}');
      }
    }
  }

  void _graphql() {
    final g = config.graphql;
    if (g['enabled'] != true) return;
    Sdl? sdl;
    final src = g['schema_source'] as String?;
    if (src != null) {
      final f = File(p.isAbsolute(src) ? src : p.join(config.baseDir, src));
      if (src.endsWith('.json')) {
        issues.err(
          'graphql.schema_source: introspection JSON is not supported, use an SDL (.graphql) file.',
        );
      } else if (!f.existsSync()) {
        issues.err('graphql.schema_source not found: ${f.path}');
      } else {
        try {
          sdl = parseSdl(f.readAsStringSync());
        } on FormatException catch (x) {
          issues.err('graphql.schema_source: ${x.message}');
        }
      }
    }
    final ops = (g['operations'] as Map?)?.cast<String, Object?>() ?? {};
    for (final e in ops.entries) {
      final d = (e.value as Map).cast<String, Object?>();
      final w = 'graphql.operations.${e.key}';
      final doc = d['document'] as String?;
      if (doc == null) {
        issues.err('$w.document is required.');
        continue;
      }
      final auth = (d['auth'] ?? 'guest') as String;
      if (!config.authProfiles.containsKey(auth)) {
        issues.err('$w.auth "$auth" is not defined under auth_profiles.');
      }
      try {
        final op = parseOperation(doc);
        if (d['type'] != null && d['type'] != op.kind) {
          issues.warn(
            '$w.type is "${d['type']}" but the document is a ${op.kind}; using ${op.kind}.',
          );
        }
        final spec = GqlOpSpec(
          e.key,
          op.kind,
          auth,
          doc.trim(),
          op.variables,
          sdl,
        );
        final root = '${pascal(e.key)}Data';
        RootInfo r;
        final warns = <String>[];
        if (d['schema'] != null) {
          r = sb.fromSchema(root, d['schema'], access: 'data');
        } else if (d['mock_response'] != null) {
          r = sb.fromMock(root, d['mock_response'], access: 'data');
        } else if (sdl != null) {
          r = sb.fromSchema(
            root,
            responseSchema(op, sdl, e.key, warns),
            access: 'data',
          );
        } else {
          r = RootInfo('Map<String, dynamic>', 'data as Map<String, dynamic>');
          issues.warn(
            '$w has no schema_source/schema/mock_response: returns Map<String, dynamic>.',
          );
        }
        warns.forEach(issues.warn);
        gqlOps.add(GqlOpBuilt(spec, r));
      } on FormatException catch (x) {
        issues.err('$w: ${x.message}');
      }
    }
  }

  void _screens() {
    final ui = config.uiConfig;
    final defs = (ui['screens'] as List?) ?? const [];
    if (!config.flag(config.generation, 'generate_screens', false)) {
      if (defs.isNotEmpty) {
        issues.warn(
          'ui_config.screens is defined but generation.generate_screens is false, no screens generated.',
        );
      }
      return;
    }
    // first pass: collect routes so navigate() targets can be checked
    final routes = <String>{};
    for (final d in defs) {
      final r = (d as Map)['route'];
      if (r is String) routes.add(normalizeRoute(r).pattern);
    }
    final ctx = UiContext(
      endpoints: endpoints,
      sb: sb,
      config: config,
      issues: issues,
      routes: routes,
    );
    final names = <String>{};
    final seenRoutes = <String>{};
    for (var i = 0; i < defs.length; i++) {
      final s = ScreenSpec.build((defs[i] as Map).cast(), i, ctx);
      if (s == null) continue;
      if (!names.add(s.name)) {
        issues.err('ui_config.screens: duplicate screen name ${s.name}.');
      }
      if (!seenRoutes.add(s.route)) {
        issues.err('ui_config.screens: duplicate route ${s.route}.');
      }
      screens.add(s);
    }
    if (screens.isNotEmpty) {
      final r = ctx;
      for (final need in [r.homeRoute, if (r.authOn) r.loginRoute]) {
        if (!routes.contains(need)) {
          issues.err(
            'A screen with route $need is required (auth_flow.routes / redirects point to it).',
          );
        }
      }
    }
  }
}
