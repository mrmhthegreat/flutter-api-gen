import 'dart:io';
import 'dart:isolate';

import 'package:jinja/jinja.dart';
import 'package:jinja/loaders.dart';
import 'package:path/path.dart' as p;

import 'casing.dart';
import 'config.dart';
import 'project.dart';
import 'validator.dart';

// ---------------------------------------------------------------- helpers ---

String q(String s) => "'${escapeDart(s)}'";

final _envRe = RegExp(r'\$\{(\w+)(?::-([^}]*))?\}');

/// "${API_URL}" → runtime dotenv lookup; "${A:-x}" → with default; else literal.
String dartExpr(String s) {
  final ms = _envRe.allMatches(s).toList();
  if (ms.isEmpty) return q(s);
  String lookup(Match m) => "dotenv.env['${m[1]}'] ?? ${q(m[2] ?? '')}";
  if (ms.length == 1 && ms.first.start == 0 && ms.first.end == s.length) {
    return '(${lookup(ms.first)})';
  }
  final b = StringBuffer("'");
  var last = 0;
  for (final m in ms) {
    b
      ..write(escapeDart(s.substring(last, m.start)))
      ..write('\${${lookup(m)}}');
    last = m.end;
  }
  b
    ..write(escapeDart(s.substring(last)))
    ..write("'");
  return b.toString();
}

// ---------------------------------------------------------- auth profiles ---

class _Profile {
  _Profile(this.name, this.type, this.lines);
  final String name, type;
  final List<String> lines;
  Json toMap() => {'name': name, 'type': type, 'lines': lines};
}

_Profile _buildProfile(
  String name,
  Json def,
  Set<String> pkgs,
  String storageIdentifier,
) {
  final type = def['type'] as String;
  final lines = <String>[];
  String storageRead(String key) => "(await storage.read(${q(key)}) ?? '')";

  String headerExpr(Json h, Map<String, String> vars, Json? sig) {
    final v = (h['value'] ?? '') as String;
    switch (h['source']) {
      case 'storage':
        return storageRead(h['storage_key'] as String);
      case 'auto':
        switch (h['compute']) {
          case 'unix_epoch_ms':
            return 'DateTime.now().millisecondsSinceEpoch.toString()';
          case 'uuid_v4':
            pkgs.add('uuid');
            return 'const Uuid().v4()';
          default:
            return 'DateTime.now().toUtc().toIso8601String()';
        }
      case 'computed':
        pkgs.add('crypto');
        final sc = (sig?['secret'] as Map?) ?? {};
        final fields = ((sig?['fields'] as List?) ?? []).map(
          (f) => vars[f] ?? q('$f'),
        );
        final alg = (sig?['algorithm'] ?? 'hmac_sha256') as String;
        return "signHmac(${dartExpr('${sc['value'] ?? ''}')}, [${fields.join(', ')}].join('|'), ${q(alg)})";
      default: // env | static
        return dartExpr(v);
    }
  }

  switch (type) {
    case 'basic':
      final u = dartExpr('${(def['username'] as Map?)?['value'] ?? ''}');
      final pw = dartExpr('${(def['password'] as Map?)?['value'] ?? ''}');
      lines.add("final cred = base64Encode(utf8.encode('\${$u}:\${$pw}'));");
      lines.add("options.headers['Authorization'] = 'Basic \$cred';");
    case 'header':
      for (final e in ((def['headers'] as Map?) ?? {}).entries) {
        lines.add(
          "options.headers[${q('${e.key}')}] = ${headerExpr((e.value as Map).cast(), {}, null)};",
        );
      }
    case 'bearer':
      final tk = (def['token'] as Map?)?.cast<String, Object?>() ?? {};
      final key = (tk['storage_key'] ?? 'access_token') as String;
      lines.add('final token = ${storageRead(key)};');
      lines.add(
        "if (token.isNotEmpty) options.headers['Authorization'] = '${tk['name'] ?? 'Bearer'} \$token';",
      );
    case 'custom':
      final vars = <String, String>{};
      var i = 0;
      for (final e in ((def['headers'] as Map?) ?? {}).entries) {
        final v = 'v${i++}';
        lines.add(
          'final $v = ${headerExpr((e.value as Map).cast(), vars, (def['signature_config'] as Map?)?.cast())};',
        );
        lines.add("options.headers[${q('${e.key}')}] = $v;");
        vars['${e.key}'] = v;
      }
  }
  return _Profile(name, type, lines);
}

// -------------------------------------------------------------- renderer ----

class Renderer {
  Renderer(List<String> paths)
    : env = Environment(
        loader: FileSystemLoader(paths: paths, extensions: {'j2'}),
        filters: {
          'camel': (String s) => camel(s),
          'pascal': (String s) => pascal(s),
          'snake': (String s) => snake(s),
          'quote': (String s) => q(s),
          'dart_expr': (String s) => dartExpr(s),
        },
        trimBlocks: true,
        leftStripBlocks: true,
        keepTrailingNewLine: true,
      );

  final Environment env;

  String render(String template, Json ctx) {
    try {
      return env.getTemplate(template).render(ctx);
    } on ConfigException {
      rethrow;
    } catch (e) {
      throw ConfigException([
        'Template "$template" failed: $e (searched templates_dir, then built-in templates)',
      ]);
    }
  }
}

// ------------------------------------------------------------- generator ----

class PlanItem {
  PlanItem(this.template, this.output, [this.extra]);
  final String template, output;
  final Json? extra; // merged over the shared context (e.g. {'s': screen})
}

class GenerateResult {
  GenerateResult(this.files, this.packages, this.warnings);
  final Map<String, String> files; // relative path → content
  final Set<String> packages;
  final List<String> warnings;
}

class Generator {
  Generator(this.config);
  final AppConfig config;

  static Future<String> builtinTemplates() async {
    final uri = await Isolate.resolvePackageUri(
      Uri.parse('package:flutter_api_gen/templates/'),
    );
    if (uri == null) {
      throw ConfigException(['Cannot locate built-in templates.']);
    }
    return uri.toFilePath();
  }

  Future<GenerateResult> build() async {
    if (!config.isResolved) await config.resolveSources();
    final res = analyze(config);
    if (res.errors.isNotEmpty) throw ConfigException(res.errors, res.warnings);
    final prj = res.project!;
    final ctx = _context(prj);
    final pkgs = (ctx['pkgs'] as List).cast<String>().toSet();

    final c = config;
    final sm = c.stateManagement;
    final routing = c.routing;
    final screens = prj.screensOn;
    final hasList = prj.screens.any((s) => s.type.endsWith('list'));
    final plan = <PlanItem>[
      if (prj.sb.models.isNotEmpty)
        PlanItem('models/models.dart.j2', 'models/models.dart'),
      PlanItem('core/api_exceptions.dart.j2', 'core/api_exceptions.dart'),
      PlanItem('core/token_storage.dart.j2', 'core/token_storage.dart'),
      PlanItem('core/auth_interceptor.dart.j2', 'core/auth_interceptor.dart'),
      PlanItem('core/api_client.dart.j2', 'core/api_client.dart'),
      if (prj.endpoints.isNotEmpty)
        PlanItem('api/api_service.dart.j2', 'api/api_service.dart'),
      if (prj.graphqlOn)
        PlanItem(
          'graphql/graphql_service.dart.j2',
          'graphql/graphql_service.dart',
        ),
      PlanItem('core/app_container.dart.j2', 'core/app_container.dart'),
      if (prj.authOn)
        PlanItem('auth/auth_repository.dart.j2', 'auth/auth_repository.dart'),
      if (prj.authOn && c.flag(c.generation, 'generate_auth_controller', true))
        PlanItem(
          'auth/auth_controller.$sm.dart.j2',
          'auth/auth_controller.dart',
        ),
      if (screens) ...[
        PlanItem('core/ui_utils.dart.j2', 'core/ui_utils.dart'),
        PlanItem('core/nav.$routing.dart.j2', 'core/nav.dart'),
        if (hasList)
          PlanItem(
            'core/paged_controller.dart.j2',
            'core/paged_controller.dart',
          ),
        PlanItem('ui/app_theme.dart.j2', 'ui/app_theme.dart'),
        PlanItem('ui/app_router.$routing.dart.j2', 'ui/app_router.dart'),
        PlanItem('ui/generated_app.$routing.dart.j2', 'ui/generated_app.dart'),
        for (final sc in prj.screens)
          PlanItem(
            'ui/screens/${sc.type.endsWith('list') ? 'list' : sc.type}.dart.j2',
            'ui/screens/${sc.file}.dart',
            {'s': sc.toMap()},
          ),
      ],
    ];
    ctx['exports'] = [for (final i in plan) i.output]..sort();
    plan.add(PlanItem('barrel.dart.j2', 'generated.dart'));

    final dirs = [
      if (c.templatesDir != null) p.join(c.baseDir, c.templatesDir!),
      await builtinTemplates(),
    ];
    final r = Renderer(dirs);
    return GenerateResult(
      {
        for (final i in plan)
          i.output: r.render(i.template, {...ctx, ...?i.extra}),
      },
      pkgs,
      res.warnings,
    );
  }

  Json _context(Project prj) {
    final c = config;
    final pkgs = <String>{'dio', 'flutter_dotenv'};
    final profiles = [
      for (final e in c.authProfiles.entries)
        _buildProfile(e.key, (e.value as Map).cast(), pkgs, c.localStorage),
    ];
    // Several statuses may share one exception (500 and 503 -> ServerException):
    // the class is emitted once, with every field any of them needs.
    bool anyWith(Object? exception, String key) => c.errorHandling.values.any(
      (v) => (v as Map)['exception'] == exception && v[key] != null,
    );
    final declared = <Object?>{'ApiException'};
    final errors = [
      for (final e in c.errorHandling.entries)
        {
          'status': int.parse(e.key),
          'exception': (e.value as Map)['exception'],
          'declare': declared.add((e.value as Map)['exception']),
          'hasErrors': anyWith((e.value as Map)['exception'], 'errors_path'),
          'hasRetryAfter': anyWith(
            (e.value as Map)['exception'],
            'retry_after_path',
          ),
          'message': (e.value as Map)['message'],
          'messagePath': (e.value as Map)['message_path'],
          'errorsPath': (e.value as Map)['errors_path'],
          'retryAfterPath': (e.value as Map)['retry_after_path'],
        },
    ];

    final client = c.clientConfig;
    final baseUrl = (client['base_url'] ?? c.raw['base_url'] ?? '') as String;
    if (c.flag(client, 'enable_connectivity_check', false)) {
      pkgs.add('connectivity_plus');
    }
    pkgs.add(
      c.localStorage == 'secure_storage'
          ? 'flutter_secure_storage'
          : 'shared_preferences',
    );

    final af = c.authFlow;
    final authOn =
        prj.authOn && c.flag(c.generation, 'generate_auth_controller', true) ||
        prj.authOn;
    Json? login, refresh, logout, register;
    final social = <Json>[];
    if (authOn) {
      Json byName(String n) => prj.endpoints[n]!.toMap();
      login = byName((af['login'] as Map)['endpoint'] as String);
      final rf = af['refresh'] as Map?;
      if (rf?['enabled'] == true) refresh = byName(rf!['endpoint'] as String);
      final lo = (af['logout'] as Map?)?['endpoint'] as String?;
      if (lo != null) logout = byName(lo);
      final rg = (af['register'] as Map?)?['endpoint'] as String?;
      if (rg != null) register = byName(rg);
      for (final e in ((af['social_login'] as Map?) ?? {}).entries) {
        final m = (e.value as Map).cast<String, Object?>();
        if (m['enabled'] != true) continue;
        social.add({
          'provider': e.key,
          'Provider': pascal('${e.key}'),
          'endpoint': byName(m['endpoint'] as String),
          'clientId': m['client_id'] == null
              ? null
              : dartExpr('${m['client_id']}'),
        });
      }
    }
    final sm = c.stateManagement;
    pkgs.add(
      const {
        'riverpod': 'flutter_riverpod',
        'bloc': 'flutter_bloc',
        'getx': 'get',
        'provider': 'provider',
      }[sm]!,
    );
    final screensOn = prj.screensOn;
    if (screensOn) pkgs.add(c.routing == 'getx' ? 'get' : 'go_router');

    final gq = c.graphql;
    final ui = c.uiConfig;
    final theme = (ui['theme'] as Map?)?.cast<String, Object?>() ?? {};
    final hex = '${theme['primary_color'] ?? '#2563EB'}'.replaceAll('#', '');
    final authForms = prj.screens
        .where((s) => s.type == 'auth_form')
        .map((s) => s.route)
        .toList();
    final authRoutes = (af['routes'] as Map?)?.cast<String, Object?>() ?? {};

    return <String, Object?>{
      'package': c.name,
      'pkgs': pkgs.toList(),
      'models': prj.sb.models.values.map((m) => m.toMap()).toList(),
      'endpoints': prj.endpoints.values.map((s) => s.toMap()).toList(),
      'errors': errors,
      'profiles': profiles.map((p) => p.toMap()).toList(),
      'client': {
        'baseUrl': dartExpr(baseUrl),
        'timeoutMs': client['timeout_ms'] ?? 30000,
        'maxRetries': client['max_retries'] ?? 3,
        'retryCodes': client['retry_status_codes'] ?? [429, 503],
        'logging': client['logging'] ?? false,
        'connectivity': client['enable_connectivity_check'] ?? false,
        'headers': [
          for (final e in ((client['global_headers'] as Map?) ?? {}).entries)
            {'key': '${e.key}', 'value': dartExpr('${e.value}')},
        ],
      },
      'storage': c.localStorage,
      'authOn': authOn,
      'hasEndpoints': prj.endpoints.isNotEmpty,
      'auth': {
        'login': login,
        'refresh': refresh,
        'logout': logout,
        'register': register,
        'social': social,
        'tokenKey': (af['token_storage'] as Map?)?['token_key'] ?? 'auth_token',
        'refreshKey':
            (af['token_storage'] as Map?)?['refresh_token_key'] ??
            'refresh_token',
        'userKey': (af['token_storage'] as Map?)?['user_key'] ?? 'user_profile',
        'tokenPath': (af['login'] as Map?)?['token_path'] ?? 'token',
        'refreshPath':
            (af['login'] as Map?)?['refresh_token_path'] ?? 'refresh_token',
        'userPath': (af['login'] as Map?)?['user_path'] ?? 'user',
        'on401': (af['refresh'] as Map?)?['on_401'] ?? false,
        'loginRoute': dartExpr('${authRoutes['login_route'] ?? '/login'}'),
        'homeRoute': dartExpr('${authRoutes['home_route'] ?? '/home'}'),
      },
      'graphql': {
        'on': prj.graphqlOn,
        'endpoint': dartExpr('${gq['endpoint'] ?? '/graphql'}'),
        'ops': prj.gqlOps.map((o) => o.toMap()).toList(),
      },
      'opts': {
        'equality': c.flag(c.modelOptions, 'generate_equality', true),
        'toString': c.flag(c.modelOptions, 'generate_toString', true),
      },
      'sm': sm,
      'routing': c.routing,
      'screens': prj.screens.map((s) => s.toMap()).toList(),
      'screensOn': screensOn,
      'ui': {
        'seed': '0xFF${hex.toUpperCase()}',
        'material3': theme['use_material3'] ?? true,
        'themeMode': 'ThemeMode.${theme['dark_mode'] ?? 'system'}',
        'home': dartExpr('${authRoutes['home_route'] ?? '/home'}'),
        'login': dartExpr('${authRoutes['login_route'] ?? '/login'}'),
        'publicRoutes': [
          for (final r in {
            ...authForms,
            if (authRoutes['onboarding_route'] != null)
              '${authRoutes['onboarding_route']}',
          })
            dartExpr(r),
        ],
        'guard': authOn && c.flag(af, 'redirect_if_not_authenticated', true),
        'checkOnStart': authOn && c.flag(af, 'check_auth_on_start', true),
        'routes':
            [
              for (final s in prj.screens)
                {
                  'pattern': s.route,
                  'pathLiteral': dartExpr(s.route),
                  'name': s.name,
                  'file': s.file,
                  'isParam': s.route.contains(':'),
                },
            ]..sort(
              (a, b) => ((a['isParam'] as bool) ? 1 : 0).compareTo(
                (b['isParam'] as bool) ? 1 : 0,
              ),
            ),
      },
      'cfg': c.raw,
    };
  }

  /// Writes files, optionally formats them. Returns written paths.
  Future<List<String>> write(
    GenerateResult out,
    String outputDir, {
    bool format = true,
  }) async {
    final written = <String>[];
    for (final e in out.files.entries) {
      final f = File(p.join(outputDir, e.key));
      f.parent.createSync(recursive: true);
      f.writeAsStringSync(e.value);
      written.add(f.path);
    }
    if (format && written.isNotEmpty) {
      try {
        final r = await Process.run('dart', ['format', ...written]);
        if (r.exitCode != 0) {
          stderr.writeln('dart format reported: ${r.stderr}');
        }
      } on ProcessException {
        stderr.writeln('`dart` not found on PATH, skipped formatting.');
      }
    }
    return written;
  }
}
