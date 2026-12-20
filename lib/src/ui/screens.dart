import '../casing.dart';
import '../config.dart';
import '../endpoints.dart';
import '../issues.dart';
import '../schema.dart';

const screenTypes = {
  'auth_form',
  'dashboard',
  'paginated_list',
  'list',
  'detail',
  'form',
  'settings',
};
const allowedIcons = {
  'add',
  'add_circle',
  'arrow_back',
  'article',
  'bar_chart',
  'camera_alt',
  'check',
  'close',
  'dashboard',
  'delete',
  'download',
  'edit',
  'email',
  'favorite',
  'filter_list',
  'help',
  'home',
  'info',
  'language',
  'link',
  'list',
  'lock',
  'logout',
  'menu',
  'more_vert',
  'notifications',
  'palette',
  'person',
  'refresh',
  'search',
  'security',
  'settings',
  'share',
  'star',
  'upload',
  'web',
};

String label(String key) {
  final w = words(key);
  if (w.isEmpty) return key;
  return '${w.first[0].toUpperCase()}${w.first.substring(1)}${w.length > 1 ? ' ${w.skip(1).join(' ')}' : ''}';
}

String dq(String s) =>
    "'${s.replaceAll(r'\', r'\\').replaceAll("'", r"\'").replaceAll(r'$', r'\$')}'";

/// `/websites/{id}` or `/websites/:id` → `/websites/:id` (+ param names).
({String pattern, List<String> params}) normalizeRoute(String r) {
  final params = <String>[];
  final pat = r.replaceAllMapped(RegExp(r'\{(\w+)\}|:(\w+)'), (m) {
    params.add(m[1] ?? m[2]!);
    return ':${m[1] ?? m[2]}';
  });
  return (pattern: pat, params: params);
}

class ActionSpec {
  ActionSpec(this.kind, [this.path]);
  final String kind; // navigate | pop | pop_and_refresh | logout
  final String? path;
}

ActionSpec? parseAction(String? s) {
  if (s == null) return null;
  final t = s.trim();
  if (t == 'pop') return ActionSpec('pop');
  if (t == 'logout') return ActionSpec('logout');
  final m = RegExp(r'^(navigate|pop_and_refresh)\((.*)\)$').firstMatch(t);
  if (m == null) return null;
  final path = m[2]!.trim();
  return ActionSpec(m[1]!, path.isEmpty ? null : path);
}

/// Everything screen specs need from the rest of the project.
class UiContext {
  UiContext({
    required this.endpoints,
    required this.sb,
    required this.config,
    required this.issues,
    required this.routes,
  });
  final Map<String, EndpointSpec> endpoints;
  final SchemaBuilder sb;
  final AppConfig config;
  final Issues issues;
  final Set<String> routes; // normalized route patterns of declared screens

  String get loginRoute =>
      ((config.authFlow['routes'] as Map?)?['login_route'] ?? '/login')
          as String;
  String get homeRoute =>
      ((config.authFlow['routes'] as Map?)?['home_route'] ?? '/home') as String;
  bool get authOn => config.authFlow['enabled'] == true;
}

class ScreenSpec {
  ScreenSpec._(this.name, this.file, this.route, this.type, this.data);
  final String name, file, route, type;
  final Json data;
  List<String> routeParams = [];

  Json toMap() => {
    'name': name,
    'file': file,
    'route': route,
    'type': type,
    'routeParams': routeParams,
    ...data,
  };

  /// Builds one screen. Reports problems into `ctx.issues` and returns null if unusable.
  static ScreenSpec? build(Json def, int index, UiContext ctx) {
    final is_ = ctx.issues;
    final name = def['name'] as String?;
    final where = 'ui_config.screens[$index]${name != null ? ' ($name)' : ''}';
    if (name == null || !RegExp(r'^[A-Z][A-Za-z0-9]*$').hasMatch(name)) {
      is_.err('$where.name must be PascalCase (e.g. HomeScreen).');
      return null;
    }
    final type = (def['type'] ?? '') as String;
    if (!screenTypes.contains(type)) {
      is_.err('$where.type "$type" invalid (${screenTypes.join(' | ')}).');
      return null;
    }
    final routeRaw = def['route'] as String?;
    if (routeRaw == null || !routeRaw.startsWith('/')) {
      is_.err('$where.route is required and must start with "/".');
      return null;
    }
    final nr = normalizeRoute(routeRaw);
    final spec = ScreenSpec._(name, snake(name), nr.pattern, type, {});
    spec.routeParams = nr.params;
    final b = _Builder(spec, def, ctx, where);
    switch (type) {
      case 'auth_form':
        b.authForm();
      case 'dashboard':
        b.dashboard();
      case 'paginated_list' || 'list':
        b.list(paginated: type == 'paginated_list');
      case 'detail':
        b.detail();
      case 'form':
        b.form();
      case 'settings':
        b.settings();
    }
    return spec;
  }
}

class _Builder {
  _Builder(this.s, this.def, this.ctx, this.where);
  final ScreenSpec s;
  final Json def;
  final UiContext ctx;
  final String where;
  Issues get is_ => ctx.issues;

  EndpointSpec? endpoint(String? n, {String key = 'endpoint'}) {
    if (n == null) {
      is_.err('$where.$key is required.');
      return null;
    }
    final e = ctx.endpoints[n];
    if (e == null) is_.err('$where.$key "$n" not found in endpoints.');
    return e;
  }

  // ----- shared pieces -----

  /// Dart string literal for a path that may contain `{field}` placeholders.
  String _pathLiteral(String path, {String? itemVar, Set<String>? itemKeys}) {
    String esc(String x) => x
        .replaceAll(r'\', r'\\')
        .replaceAll("'", r"\'")
        .replaceAll(r'$', r'\$');
    final b = StringBuffer("'");
    var last = 0;
    for (final m in RegExp(r'\{(\w+)\}').allMatches(path)) {
      b.write(esc(path.substring(last, m.start)));
      final k = m[1]!;
      if (itemVar != null) {
        if (itemKeys != null && !itemKeys.contains(k)) {
          is_.err(
            '$where: "{$k}" in "$path" is not a field of the list item (fields: ${itemKeys.join(', ')}).',
          );
        }
        b.write("\${$itemVar['$k']}");
      } else {
        if (!s.routeParams.contains(k)) {
          is_.err(
            '$where: "{$k}" in "$path" is not a route parameter of ${s.route} (params: ${s.routeParams.isEmpty ? 'none' : s.routeParams.join(', ')}).',
          );
        }
        b.write("\${widget.params['$k']}");
      }
      last = m.end;
    }
    b
      ..write(esc(path.substring(last)))
      ..write("'");
    return b.toString();
  }

  Json? action(
    Object? raw, {
    String? itemVar,
    Set<String>? itemKeys,
    bool inList = false,
    required String ctxName,
  }) {
    if (raw == null) return null;
    final a = parseAction('$raw');
    if (a == null) {
      is_.err(
        '$where.$ctxName: invalid action "$raw" (navigate(/path) | pop | pop_and_refresh(/path) | logout).',
      );
      return null;
    }
    if (a.kind == 'logout' && !ctx.authOn) {
      is_.err('$where.$ctxName: logout needs auth_flow.enabled.');
    }
    final path = a.path == null ? null : normalizeRoute(a.path!).pattern;
    if (path != null && a.kind == 'navigate') {
      final target = a.path!.replaceAllMapped(RegExp(r'\{\w+\}'), (m) => ':x');
      final bare = normalizeRoute(
        a.path!.replaceAll(RegExp(r'\{(\w+)\}'), ':x'),
      ).pattern;
      final known = ctx.routes.any(
        (r) => r.replaceAll(RegExp(r':\w+'), ':x') == bare,
      );
      if (!known) {
        is_.warn(
          '$where.$ctxName: route "${a.path}" is not declared in ui_config.screens ($target).',
        );
      }
    }
    final String? dartPath = a.path == null
        ? null
        : _pathLiteral(
            a.path!.replaceAllMapped(RegExp(r':(\w+)'), (m) => '{${m[1]}}'),
            itemVar: itemVar,
            itemKeys: itemKeys,
          );
    final login = dq(ctx.loginRoute);
    String code;
    switch (a.kind) {
      case 'navigate':
        code = inList
            ? 'final r = await AppNav.push<bool>(context, $dartPath);\n if (r == true) _refresh();'
            : 'await AppNav.push<bool>(context, $dartPath);';
      case 'pop_and_refresh':
        code = a.path == null
            ? 'AppNav.pop<bool>(context, true);'
            : 'AppNav.popOr<bool>(context, $dartPath, true);';
      case 'pop':
        code = 'AppNav.pop<bool>(context);';
      default: // logout
        code =
            'await AppContainer.instance.auth.logout();\n if (!mounted) return;\n AppNav.go(context, $login);';
    }
    return {'kind': a.kind, 'code': code};
  }

  String? appBarTitle(String fallback) =>
      ((def['app_bar'] as Map?)?['title'] ?? def['title'] ?? fallback)
          as String?;

  List<Json> appBarActions({String? itemVar}) {
    final out = <Json>[];
    for (final a
        in ((def['app_bar'] as Map?)?['actions'] as List?) ?? const []) {
      final m = (a as Map).cast<String, Object?>();
      final icon = '${m['icon'] ?? 'more_vert'}';
      if (!allowedIcons.contains(icon)) {
        is_.err(
          '$where.app_bar.actions: icon "$icon" not allowed (${(allowedIcons.toList()..sort()).join(', ')}).',
        );
      }
      final act = action(
        m['on_tap'],
        ctxName: 'app_bar.actions.on_tap',
        inList: s.type.endsWith('list'),
      );
      if (act != null) {
        out.add({
          'icon': icon,
          'tooltip': m['tooltip'] ?? label(icon),
          'action': act,
        });
      }
    }
    return out;
  }

  Json fieldFor(Param p, Json? ov) {
    var input = (ov?['input'] ?? '') as String;
    if (input.isEmpty) {
      final n = p.key.toLowerCase();
      input = n.contains('password')
          ? 'password'
          : n.contains('email')
          ? 'email'
          : (n == 'url' || n.endsWith('_url'))
          ? 'url'
          : (p.type == 'int' || p.type == 'double')
          ? 'number'
          : p.type == 'bool'
          ? 'switch'
          : 'text';
    }
    const inputs = {
      'text',
      'email',
      'password',
      'url',
      'number',
      'multiline_text',
      'switch',
    };
    if (!inputs.contains(input)) {
      is_.err(
        '$where: field "${p.key}" input "$input" invalid (${inputs.join(' | ')}).',
      );
    }
    if (!{'String', 'int', 'double', 'bool'}.contains(p.type)) {
      is_.err(
        '$where: field "${p.key}" has type ${p.type}, which forms cannot edit (use String/int/double/bool).',
      );
    }
    final c = '_${p.name}Ctrl';
    final t = p.type;
    final String expr;
    if (input == 'switch') {
      expr = '_${p.name}Value';
    } else if (t == 'int') {
      expr = p.nullable
          ? 'int.tryParse($c.text.trim())'
          : 'int.parse($c.text.trim())';
    } else if (t == 'double') {
      expr = p.nullable
          ? 'double.tryParse($c.text.trim())'
          : 'double.parse($c.text.trim())';
    } else {
      expr = p.nullable
          ? '($c.text.trim().isEmpty ? null : $c.text.trim())'
          : '$c.text.trim()';
    }
    return {
      'name': p.name,
      'key': p.key,
      'label': ov?['label'] ?? label(p.key),
      'input': input,
      'ctrl': c,
      'required': !p.nullable && input != 'switch',
      'obscure': input == 'password',
      'multiline': input == 'multiline_text',
      'isSwitch': input == 'switch',
      'numeric': t == 'int' || t == 'double' ? t : null,
      'keyboard': switch (input) {
        'email' => 'TextInputType.emailAddress',
        'url' => 'TextInputType.url',
        'number' => 'TextInputType.number',
        'multiline_text' => 'TextInputType.multiline',
        _ => 'TextInputType.text',
      },
      'valueExpr': expr,
    };
  }

  /// Resolves `fields:` against an endpoint's body params. Returns fields + call args.
  ({List<Json> fields, List<String> args}) formFor(
    EndpointSpec e, {
    bool pathFromRoute = true,
  }) {
    final overrides = <String, Json>{};
    final order = <String>[];
    for (final f in (def['fields'] as List?) ?? const []) {
      final m = (f as Map).cast<String, Object?>();
      final key = '${m['param']}';
      if (!e.body.containsKey(key)) {
        is_.err(
          '$where.fields: "$key" is not a body_param of endpoint ${e.name} (has: ${e.body.keys.join(', ')}).',
        );
        continue;
      }
      overrides[key] = m;
      order.add(key);
    }
    final keys = order.isEmpty ? e.body.keys.toList() : order;
    final fields = [for (final k in keys) fieldFor(e.body[k]!, overrides[k])];
    final args = <String>[];
    for (final p in e.pathParams.values) {
      if (!pathFromRoute) continue;
      if (!s.routeParams.contains(p.key)) {
        is_.err(
          '$where: endpoint ${e.name} needs path param "${p.key}" but route ${s.route} has no :${p.key}.',
        );
      }
      args.add('${p.name}: ${routeExpr(p)}');
    }
    for (final k in keys) {
      args.add(
        '${e.body[k]!.name}: ${fields.firstWhere((f) => f['key'] == k)['valueExpr']}',
      );
    }
    for (final p in e.body.values.where(
      (p) => !p.nullable && !keys.contains(p.key),
    )) {
      is_.err(
        '$where: required param "${p.key}" of ${e.name} is not in fields.',
      );
    }
    return (fields: fields, args: args);
  }

  String routeExpr(Param p) {
    final v = "widget.params['${p.key}']!";
    return switch (p.type) {
      'int' => 'int.parse($v)',
      'double' => 'double.parse($v)',
      _ => v,
    };
  }

  // ----- screen types -----

  void authForm() {
    if (!ctx.authOn) is_.err('$where: auth_form needs auth_flow.enabled.');
    final act = (def['auth_action'] ?? 'login') as String;
    final af = ctx.config.authFlow;
    String? epName;
    if (act == 'login') {
      epName = (af['login'] as Map?)?['endpoint'] as String?;
    } else if (act == 'register') {
      epName = (af['register'] as Map?)?['endpoint'] as String?;
      if (epName == null) {
        is_.err(
          '$where: auth_action: register needs auth_flow.register.endpoint.',
        );
      }
    } else {
      is_.err('$where.auth_action "$act" invalid (login | register).');
    }
    final e = epName == null ? null : ctx.endpoints[epName];
    if (e == null) return;
    final f = formFor(e, pathFromRoute: false);
    final redirect = act == 'login'
        ? ((af['login'] as Map?)?['redirect_route'] ?? ctx.homeRoute)
        : ((af['register'] as Map?)?['redirect_route'] ?? ctx.loginRoute);
    final social = <Json>[];
    for (final p in ((def['social'] as List?) ?? const [])) {
      final prov = '$p';
      final sl = ((af['social_login'] as Map?)?[prov] as Map?);
      if (sl == null || sl['enabled'] != true) {
        is_.err(
          '$where.social: "$prov" is not enabled under auth_flow.social_login.',
        );
        continue;
      }
      final ep = ctx.endpoints[sl['endpoint']];
      if (ep == null || ep.body.length != 1) {
        is_.err(
          '$where.social: endpoint of $prov must have exactly one body param (the token).',
        );
        continue;
      }
      social.add({
        'provider': prov,
        'method': 'loginWith${pascal(prov)}',
        'arg': ep.body.values.first.name,
        'label': 'Continue with ${label(prov)}',
      });
    }
    final links = <Json>[];
    for (final l in (def['footer_links'] as List?) ?? const []) {
      final m = (l as Map).cast<String, Object?>();
      final a = action(m['on_tap'], ctxName: 'footer_links.on_tap');
      if (a != null) links.add({'text': m['text'] ?? '', 'action': a});
    }
    s.data.addAll({
      'title': appBarTitle(act == 'login' ? 'Sign in' : 'Create account'),
      'action': act,
      'fields': f.fields,
      'callArgs': f.args.join(', '),
      'submitLabel':
          def['submit_label'] ??
          (act == 'login' ? 'Sign in' : 'Create account'),
      'redirect': dq('$redirect'),
      'homeRoute': dq(ctx.homeRoute),
      'social': social,
      'links': links,
    });
  }

  void dashboard() {
    final e = endpoint(def['endpoint'] as String?);
    if (e == null) return;
    if (e.pathParams.isNotEmpty ||
        e.body.isNotEmpty ||
        e.query.values.any((p) => !p.nullable)) {
      is_.err(
        '$where: dashboard endpoint ${e.name} must not require parameters.',
      );
    }
    if (!e.response.hasResponse) {
      is_.err(
        '$where: endpoint ${e.name} has no response schema/mock_response.',
      );
    }
    final sections = <Json>[];
    for (final sec in (def['sections'] as List?) ?? const []) {
      final m = (sec as Map).cast<String, Object?>();
      final w = '${m['widget']}';
      final src = '${m['source'] ?? ''}';
      final t = ctx.sb.resolvePath(e.response.ty, src);
      if (w == 'metric_grid') {
        if (t == null || t.kind != Kind.model) {
          is_.err(
            '$where: metric_grid source "$src" is not an object in ${e.name} response.',
          );
        }
        sections.add({
          'widget': w,
          'source': dq(src),
          'title': m['title'],
          'fields': [
            for (final f in (m['fields'] as List?) ?? const []) dq('$f'),
          ],
        });
      } else if (w == 'activity_list') {
        final keys = ctx.sb
            .fieldsAt(e.response.ty, src, listElement: true)
            ?.map((f) => f.jsonKey)
            .toSet();
        if (keys == null) {
          is_.err(
            '$where: activity_list source "$src" is not a list of objects in ${e.name} response.',
          );
        } else {
          for (final k in ['title_field', 'subtitle_field']) {
            if (m[k] != null && !keys.contains(m[k])) {
              is_.err(
                '$where: $k "${m[k]}" not in item fields (${keys.join(', ')}).',
              );
            }
          }
        }
        sections.add({
          'widget': w,
          'source': dq(src),
          'title': m['title'],
          'titleField': dq('${m['title_field'] ?? 'id'}'),
          'subtitleField': m['subtitle_field'] == null
              ? null
              : dq('${m['subtitle_field']}'),
        });
      } else {
        is_.err(
          '$where.sections.widget "$w" invalid (metric_grid | activity_list).',
        );
      }
    }
    s.data.addAll({
      'title': appBarTitle('Dashboard'),
      'call': 'AppContainer.instance.api.${dartIdent(e.name)}()',
      'pullToRefresh': def['pull_to_refresh'] ?? true,
      'sections': sections,
      'actions': appBarActions(),
    });
  }

  void list({required bool paginated}) {
    final e = endpoint(def['endpoint'] as String?);
    if (e == null) return;
    final dataPath = def['data_path'] as String?;
    final keys = ctx.sb
        .fieldsAt(e.response.ty, dataPath, listElement: true)
        ?.map((f) => f.jsonKey)
        .toSet();
    final rootIsList = e.response.ty?.kind == Kind.list;
    if (keys == null && !(rootIsList && dataPath == null)) {
      is_.err(
        '$where: data_path "${dataPath ?? ''}" does not lead to a list of objects in ${e.name} response.',
      );
    }
    final pag = ctx.config.pagination;
    final limit = def['limit'] ?? pag['default_limit'] ?? 20;
    final names = {
      'page': (pag['page_param'] ?? 'page') as String,
      'limit': (pag['limit_param'] ?? 'limit') as String,
      'offset': (pag['offset_param'] ?? 'offset') as String,
      'search': (def['search_param'] ?? '') as String,
    };
    final args = <String>[];
    void bind(String key, String expr) {
      if (key.isEmpty || !e.query.containsKey(key)) return;
      args.add('${e.query[key]!.name}: $expr');
    }

    if (paginated) {
      bind(names['page']!, 'page');
      bind(names['limit']!, 'limit');
      bind(names['offset']!, '(page - 1) * limit');
      if (!e.query.containsKey(names['page']) &&
          !e.query.containsKey(names['offset'])) {
        is_.warn(
          '$where: ${e.name} declares neither "${names['page']}" nor "${names['offset']}" query param, pagination will refetch page 1.',
        );
      }
    }
    bind(names['search']!, 'search');
    if (names['search']!.isNotEmpty && !e.query.containsKey(names['search'])) {
      is_.err(
        '$where.search_param "${names['search']}" is not a query_param of ${e.name}.',
      );
    }
    for (final p in e.pathParams.values) {
      is_.err(
        '$where: list endpoint ${e.name} has path param "${p.key}", lists cannot supply it.',
      );
    }

    final card = (def['item_card'] as Map?)?.cast<String, Object?>() ?? {};
    for (final k in ['title', 'subtitle', 'badge', 'leading']) {
      if (card[k] != null && keys != null && !keys.contains(card[k])) {
        is_.err(
          '$where.item_card.$k "${card[k]}" is not a field of the item (fields: ${keys.join(', ')}).',
        );
      }
    }
    if (card['title'] == null) is_.err('$where.item_card.title is required.');

    Json? del;
    final sd = (def['swipe_delete'] as Map?)?.cast<String, Object?>();
    if (sd != null) {
      final de = endpoint(
        sd['endpoint'] as String?,
        key: 'swipe_delete.endpoint',
      );
      if (de != null) {
        final dargs = <String>[];
        for (final p in de.pathParams.values) {
          final k = keys == null
              ? null
              : (keys.contains(p.key)
                    ? p.key
                    : (keys.contains('id') ? 'id' : null));
          if (k == null && keys != null) {
            is_.err(
              '$where.swipe_delete: cannot fill path param "${p.key}" of ${de.name} from item fields.',
            );
          }
          final raw = "item['${k ?? p.key}']";
          dargs.add(
            '${p.name}: ${p.type == 'int' ? '($raw as num).toInt()' : '$raw as ${p.type}'}',
          );
        }
        del = {
          'call':
              'AppContainer.instance.api.${dartIdent(de.name)}(${dargs.join(', ')})',
          'confirm': sd['confirm'] ?? true,
        };
      }
    }

    final tap = action(
      card['on_tap'],
      itemVar: 'item',
      itemKeys: keys,
      inList: true,
      ctxName: 'item_card.on_tap',
    );
    s.data.addAll({
      'title': appBarTitle('List'),
      'call':
          'AppContainer.instance.api.${dartIdent(e.name)}(${args.join(', ')})',
      'dataPath': dataPath == null ? null : dq(dataPath),
      'paginated': paginated,
      'limit': limit,
      'searchable': names['search']!.isNotEmpty,
      'actions': appBarActions(),
      'card': {
        'title': dq('${card['title']}'),
        'subtitle': card['subtitle'] == null ? null : dq('${card['subtitle']}'),
        'badge': card['badge'] == null ? null : dq('${card['badge']}'),
        'leading': card['leading'] == null ? null : dq('${card['leading']}'),
        'onTap': tap,
      },
      'delete': del,
      'emptyText': def['empty_text'] ?? 'Nothing here yet',
    });
  }

  void detail() {
    final e = endpoint(def['endpoint'] as String?);
    if (e == null) return;
    if (e.body.isNotEmpty) {
      is_.err('$where: detail endpoint ${e.name} must not take a body.');
    }
    final args = <String>[];
    for (final p in e.pathParams.values) {
      if (!s.routeParams.contains(p.key)) {
        is_.err(
          '$where: endpoint ${e.name} needs :${p.key} in route ${s.route}.',
        );
      }
      args.add('${p.name}: ${routeExpr(p)}');
    }
    for (final p in e.query.values.where((p) => !p.nullable)) {
      is_.err(
        '$where: detail endpoint ${e.name} has required query param "${p.key}".',
      );
    }
    if (!e.response.hasResponse) {
      is_.err(
        '$where: endpoint ${e.name} has no response schema/mock_response.',
      );
    }
    s.data.addAll({
      'title': appBarTitle('Details'),
      'call':
          'AppContainer.instance.api.${dartIdent(e.name)}(${args.join(', ')})',
      'fields': [
        for (final f in (def['fields'] as List?) ?? const []) dq('$f'),
      ],
      'actions': appBarActions(),
    });
  }

  void form() {
    final e = endpoint(def['endpoint'] as String?);
    if (e == null) return;
    final f = formFor(e);
    final ok = action(
      def['on_success'] ?? 'pop_and_refresh()',
      ctxName: 'on_success',
    );
    s.data.addAll({
      'title': appBarTitle('Form'),
      'fields': f.fields,
      'call':
          'AppContainer.instance.api.${dartIdent(e.name)}(${f.args.join(', ')})',
      'submitLabel': def['submit_label'] ?? 'Save',
      'onSuccess': ok,
      'successMessage': def['success_message'],
    });
  }

  void settings() {
    final secs = <Json>[];
    for (final sec in (def['sections'] as List?) ?? const []) {
      final m = (sec as Map).cast<String, Object?>();
      final items = <Json>[];
      for (final it in (m['items'] as List?) ?? const []) {
        final im = (it as Map).cast<String, Object?>();
        final icon = '${im['icon'] ?? 'chevron_right'}';
        if (icon != 'chevron_right' && !allowedIcons.contains(icon)) {
          is_.err('$where: icon "$icon" not allowed.');
        }
        final a = action(im['on_tap'], ctxName: 'sections.items.on_tap');
        if (a != null) {
          items.add({'title': im['title'] ?? '', 'icon': icon, 'action': a});
        }
      }
      secs.add({'title': m['title'], 'items': items});
    }
    if (secs.isEmpty) is_.warn('$where: settings screen has no sections.');
    s.data.addAll({'title': appBarTitle('Settings'), 'sections': secs});
  }
}
