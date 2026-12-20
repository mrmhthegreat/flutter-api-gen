import 'config.dart';
import 'endpoints.dart';
import 'issues.dart';
import 'project.dart';

const supportedState = {'riverpod', 'bloc', 'getx', 'provider'};
const supportedRouting = {'go_router', 'getx'};
const supportedStorage = {'secure_storage', 'shared_preferences'};
const _authTypes = {'none', 'basic', 'header', 'bearer', 'custom'};
const _knownTop = {
  'name',
  'base_url',
  'output_dir',
  'project',
  'generation',
  'model_options',
  'client_config',
  'auth_flow',
  'auth_profiles',
  'error_handling',
  'pagination',
  'endpoints',
  'api_sources',
  'graphql',
  'ui_config',
};

const _knownKeys = <String, Set<String>>{
  'project': {'state_management', 'routing', 'local_storage', 'templates_dir'},
  'generation': {'generate_auth_controller', 'generate_screens'},
  'model_options': {
    'snake_case_to_camel',
    'generate_equality',
    'generate_toString',
    'nullable_by_default',
  },
  'client_config': {
    'base_url',
    'timeout_ms',
    'max_retries',
    'retry_status_codes',
    'logging',
    'enable_connectivity_check',
    'global_headers',
  },
  'pagination': {'default_limit', 'limit_param', 'page_param', 'offset_param'},
  'auth_flow': {
    'enabled',
    'token_storage',
    'login',
    'register',
    'refresh',
    'logout',
    'social_login',
    'routes',
    'check_auth_on_start',
    'redirect_if_not_authenticated',
  },
  'auth_flow.token_storage': {'token_key', 'refresh_token_key', 'user_key'},
  'auth_flow.login': {
    'endpoint',
    'token_path',
    'refresh_token_path',
    'user_path',
    'redirect_route',
  },
  'auth_flow.register': {'endpoint', 'redirect_route'},
  'auth_flow.refresh': {'enabled', 'endpoint', 'on_401'},
  'auth_flow.logout': {'endpoint'},
  'auth_flow.routes': {'login_route', 'home_route', 'onboarding_route'},
  'graphql': {'enabled', 'endpoint', 'schema_source', 'operations'},
  'ui_config': {'theme', 'screens'},
  'ui_config.theme': {'primary_color', 'use_material3', 'dark_mode'},
};

class Analysis {
  Analysis(this.issues, this.project);
  final Issues issues;
  final Project? project; // null when structural errors prevented building
  List<String> get errors => issues.errors;
  List<String> get warnings => issues.warnings;
}

/// The "if I enable X, what else must be on?" matrix. Collects ALL problems at
/// once. Call `config.resolveSources()` first so imported endpoints are present.
Analysis analyze(AppConfig c) {
  final is_ = Issues();
  c.sourceWarnings.forEach(is_.warn);
  _structural(c, is_);
  if (!is_.ok) return Analysis(is_, null);
  final prj = Project.build(c, is_);
  _crossChecks(c, prj, is_);
  return Analysis(is_, prj);
}

void _structural(AppConfig c, Issues is_) {
  final eps = c.endpoints;
  final profiles = c.authProfiles;

  for (final k in c.raw.keys.where((k) => !_knownTop.contains(k))) {
    is_.warn('Top-level key "$k" is unknown and will be ignored.');
  }
  _knownKeys.forEach((path, allowed) {
    Object? node = c.raw;
    for (final seg in path.split('.')) {
      node = node is Map ? node[seg] : null;
    }
    if (node is Map) {
      for (final k in node.keys.where((k) => !allowed.contains(k))) {
        is_.warn('$path.$k is not a supported option and is ignored.');
      }
    }
  });
  for (final e in c.endpoints.entries) {
    final gm = (e.value as Map)['generation_mode'];
    if (gm != null && gm != 'live') {
      is_.warn(
        'endpoints.${e.key}.generation_mode is obsolete and ignored (the response comes from schema:/mock_response:).',
      );
    }
  }
  if (!supportedState.contains(c.stateManagement)) {
    is_.err(
      'project.state_management "${c.stateManagement}" unsupported (${supportedState.join(' | ')}).',
    );
  }
  if (!supportedRouting.contains(c.routing)) {
    is_.err(
      'project.routing "${c.routing}" unsupported (${supportedRouting.join(' | ')}).',
    );
  }
  if (c.project['routing'] == 'go_router' && c.stateManagement == 'getx') {
    is_.warn(
      'routing: go_router is ignored with state_management: getx (GetX routing is used).',
    );
  }
  if (!supportedStorage.contains(c.localStorage)) {
    is_.err(
      'project.local_storage "${c.localStorage}" unsupported (${supportedStorage.join(' | ')}).',
    );
  }
  if (eps.isEmpty && c.graphql['enabled'] != true) {
    is_.err(
      'endpoints: is empty and no api_sources/graphql produced anything, nothing to generate.',
    );
  }

  for (final p in profiles.entries) {
    final t = (p.value as Map?)?['type'];
    if (!_authTypes.contains(t)) {
      is_.err(
        'auth_profiles.${p.key}.type "$t" invalid (${_authTypes.join(' | ')}).',
      );
    }
  }

  for (final e in eps.entries) {
    final d = (e.value as Map).cast<String, Object?>();
    final where = 'endpoints.${e.key}';
    if (d['path'] is! String) {
      is_.err('$where.path is required.');
      continue;
    }
    if (d['generation_mode'] == 'live') {
      is_.err(
        '$where.generation_mode: live is not supported. Add a schema:/mock_response: instead (generation is offline).',
      );
    }
    final auth = d['auth'] ?? 'guest';
    if (!profiles.containsKey(auth)) {
      is_.err('$where.auth "$auth" is not defined under auth_profiles.');
    }
    final path = d['path'] as String;
    final inPath = pathParamRe.allMatches(path).map((m) => m[1]!).toSet();
    final declared = ((d['path_params'] as Map?) ?? {}).keys
        .map((k) => '$k')
        .toSet();
    for (final m in inPath.difference(declared)) {
      is_.err('$where.path uses {$m} but path_params.$m is missing.');
    }
    for (final m in declared.difference(inPath)) {
      is_.warn('$where.path_params.$m is not used in path.');
    }
    if (!d.containsKey('mock_response') &&
        !d.containsKey('schema') &&
        '${d['method'] ?? 'GET'}'.toUpperCase() == 'GET') {
      is_.warn('$where has no schema/mock_response, a GET will return void.');
    }
  }

  for (final e in c.errorHandling.entries) {
    final where = 'error_handling.${e.key}';
    if (int.tryParse(e.key) == null) {
      is_.err('$where: the key must be an HTTP status code such as 404.');
    }
    final ex = e.value is Map ? (e.value! as Map)['exception'] : null;
    if (ex is! String || !RegExp(r'^[A-Z]\w*$').hasMatch(ex)) {
      is_.err(
        '$where.exception must be a class name such as NotFoundException.',
      );
    } else if (ex == 'NetworkException') {
      is_.err(
        '$where.exception "NetworkException" is already used for offline errors.',
      );
    }
  }

  final af = c.authFlow;
  if (af['enabled'] == true) {
    void need(String where, Object? ep) {
      if (ep == null || !eps.containsKey(ep)) {
        is_.err('$where "$ep" not found in endpoints.');
      }
    }

    need('auth_flow.login.endpoint', (af['login'] as Map?)?['endpoint']);
    final refresh = af['refresh'] as Map?;
    if (refresh?['enabled'] == true) {
      need('auth_flow.refresh.endpoint', refresh?['endpoint']);
    }
    final lo = (af['logout'] as Map?)?['endpoint'];
    if (lo != null) need('auth_flow.logout.endpoint', lo);
    final rg = (af['register'] as Map?)?['endpoint'];
    if (rg != null) need('auth_flow.register.endpoint', rg);
    for (final s in ((af['social_login'] as Map?) ?? {}).entries) {
      final m = s.value as Map;
      if (m['enabled'] == true) {
        need('auth_flow.social_login.${s.key}.endpoint', m['endpoint']);
      }
    }
    final tokenKey = (af['token_storage'] as Map?)?['token_key'];
    for (final pr in profiles.entries) {
      final m = pr.value as Map;
      final sk = (m['token'] as Map?)?['storage_key'];
      if (m['type'] == 'bearer' &&
          tokenKey != null &&
          sk != null &&
          sk != tokenKey) {
        is_.warn(
          'auth_profiles.${pr.key}.token.storage_key "$sk" differs from auth_flow.token_storage.token_key "$tokenKey": '
          'requests would read a token that login never wrote.',
        );
      }
    }
  }

  final g = c.graphql;
  if (g['enabled'] == true) {
    if (g['endpoint'] is! String) is_.err('graphql.endpoint is required.');
    if (g['operations'] is! Map || (g['operations'] as Map).isEmpty) {
      is_.err('graphql.operations is empty.');
    }
  }
}

void _crossChecks(AppConfig c, Project prj, Issues is_) {
  if (c.flag(c.generation, 'generate_screens', false) &&
      !prj.authOn &&
      c.uiConfig.isNotEmpty) {
    is_.warn(
      'Screens are generated without auth_flow: no login guard or auth_form support.',
    );
  }
}
