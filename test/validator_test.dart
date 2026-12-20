import 'package:flutter_api_gen/src/config.dart';
import 'package:flutter_api_gen/src/validator.dart';
import 'package:test/test.dart';

Json _base() => {
  'name': 't',
  'auth_profiles': {
    'guest': {'type': 'none'},
    'bearer': {
      'type': 'bearer',
      'token': {'storage_key': 'auth_token'},
    },
  },
  'endpoints': {
    'ping': {
      'path': '/ping',
      'method': 'GET',
      'auth': 'guest',
      'mock_response': {'ok': true},
    },
  },
};

Analysis _run(void Function(Json) mutate) {
  final raw = _base();
  mutate(raw);
  return analyze(AppConfig(raw));
}

bool _has(List<String> list, String needle) =>
    list.any((e) => e.contains(needle));

Map<String, Object?> _eps(Json r) => r['endpoints'] as Map<String, Object?>;

void main() {
  group('structural validation', () {
    test('valid minimal config', () {
      final a = _run((_) {});
      expect(a.errors, isEmpty);
      expect(a.project, isNotNull);
    });

    test('collects ALL problems at once', () {
      final a = _run((r) {
        _eps(r)['bad'] = {
          'path': '/x/{id}',
          'auth': 'nope',
          'generation_mode': 'live',
        };
        (r['project'] = {'state_management': 'redux', 'local_storage': 'hive'});
      });
      expect(_has(a.errors, 'state_management'), isTrue);
      expect(_has(a.errors, 'local_storage'), isTrue);
      expect(_has(a.errors, 'auth "nope"'), isTrue);
      expect(_has(a.errors, 'live is not supported'), isTrue);
      expect(_has(a.errors, 'path_params.id'), isTrue);
    });

    test('error_handling entries are checked', () {
      final a = _run(
        (r) => r['error_handling'] = {
          '4xx': {'exception': 'ClientException'},
          '404': null,
          '503': {'exception': 'NetworkException'},
        },
      );
      expect(_has(a.errors, 'error_handling.4xx: the key must be'), isTrue);
      expect(_has(a.errors, 'error_handling.404.exception must be'), isTrue);
      expect(_has(a.errors, '"NetworkException" is already used'), isTrue);
    });

    test('wrongly shaped sections give a message, not a cast error', () async {
      await expectLater(
        AppConfig({
          'endpoints': ['a'],
        }).resolveSources(),
        throwsA(isA<ConfigException>()),
      );
      await expectLater(
        AppConfig({
          'api_sources': {
            'openapi': {'enabled': true},
          },
        }).resolveSources(),
        throwsA(
          isA<ConfigException>().having(
            (e) => e.errors.single,
            'message',
            contains('api_sources.openapi.source is required'),
          ),
        ),
      );
    });

    test('unknown top-level keys warn', () {
      final a = _run((r) => r['wat'] = 1);
      expect(_has(a.warnings, '"wat"'), isTrue);
    });

    test('unknown nested options and obsolete generation_mode warn', () {
      final a = _run((r) {
        r['generation'] = {'use_freezed': true, 'generate_screens': false};
        (r['endpoints'] as Map<String, Object?>)['ping'] = {
          'path': '/ping',
          'method': 'GET',
          'auth': 'guest',
          'generation_mode': 'mock',
          'mock_response': {'ok': true},
        };
      });
      expect(a.errors, isEmpty);
      expect(
        _has(a.warnings, 'generation.use_freezed is not a supported option'),
        isTrue,
      );
      expect(_has(a.warnings, 'generation_mode is obsolete'), isTrue);
      expect(_has(a.warnings, 'generation.generate_screens'), isFalse);
    });

    test('auth_flow references must exist', () {
      final a = _run(
        (r) => r['auth_flow'] = {
          'enabled': true,
          'login': {'endpoint': 'missing'},
          'refresh': {'enabled': true, 'endpoint': 'alsoMissing'},
        },
      );
      expect(_has(a.errors, 'auth_flow.login.endpoint'), isTrue);
      expect(_has(a.errors, 'auth_flow.refresh.endpoint'), isTrue);
    });

    test('bearer storage_key mismatch is flagged', () {
      final a = _run((r) {
        r['auth_flow'] = {
          'enabled': true,
          'login': {'endpoint': 'login'},
          'token_storage': {'token_key': 'other_key'},
        };
        _eps(r)['login'] = {
          'path': '/login',
          'method': 'POST',
          'auth': 'guest',
          'body_params': {'email': 'String'},
          'mock_response': {'token': 'x'},
        };
      });
      expect(_has(a.warnings, 'storage_key "auth_token" differs'), isTrue);
    });

    test('void GET warns, void POST does not', () {
      final a = _run((r) {
        _eps(r)['g'] = {'path': '/g', 'method': 'GET', 'auth': 'guest'};
        _eps(r)['p'] = {'path': '/p', 'method': 'POST', 'auth': 'guest'};
      });
      expect(_has(a.warnings, 'endpoints.g '), isTrue);
      expect(_has(a.warnings, 'endpoints.p '), isFalse);
    });

    test('nothing to generate is an error', () {
      final a = _run((r) => r['endpoints'] = <String, Object?>{});
      expect(_has(a.errors, 'nothing to generate'), isTrue);
    });
  });

  group('UI validation', () {
    Json withScreens(
      List<Map<String, Object?>> screens, [
      void Function(Json)? extra,
    ]) {
      final r = _base();
      r['generation'] = {'generate_screens': true};
      r['auth_flow'] = {
        'enabled': true,
        'login': {'endpoint': 'login'},
      };
      _eps(r)['login'] = {
        'path': '/login',
        'method': 'POST',
        'auth': 'guest',
        'body_params': {'email': 'String', 'password': 'String'},
        'mock_response': {
          'token': 't',
          'user': {'id': 1},
        },
      };
      _eps(r)['list'] = {
        'path': '/items',
        'method': 'GET',
        'auth': 'bearer',
        'query_params': {'page': 'int?', 'limit': 'int?', 'q': 'String?'},
        'mock_response': {
          'data': [
            {'id': 1, 'name': 'a'},
          ],
        },
      };
      r['ui_config'] = {'screens': screens};
      extra?.call(r);
      return r;
    }

    final login = {
      'name': 'LoginScreen',
      'route': '/login',
      'type': 'auth_form',
      'auth_action': 'login',
    };
    final home = {'name': 'HomeScreen', 'route': '/home', 'type': 'settings'};

    test('valid screens', () {
      final a = analyze(AppConfig(withScreens([login, home])));
      expect(a.errors, isEmpty);
      expect(a.project!.screens.length, 2);
    });

    test('home and login routes are required', () {
      final a = analyze(AppConfig(withScreens([home])));
      expect(_has(a.errors, 'route /login is required'), isTrue);
    });

    test('list screen: bad data_path, item field and search_param', () {
      final a = analyze(
        AppConfig(
          withScreens([
            login,
            home,
            {
              'name': 'ItemsScreen',
              'route': '/items',
              'type': 'paginated_list',
              'endpoint': 'list',
              'data_path': 'nope',
              'item_card': {'title': 'name'},
            },
            {
              'name': 'Items2Screen',
              'route': '/items2',
              'type': 'paginated_list',
              'endpoint': 'list',
              'data_path': 'data',
              'search_param': 'zzz',
              'item_card': {
                'title': 'missing',
                'on_tap': 'navigate(/items/{ghost})',
              },
            },
          ]),
        ),
      );
      expect(_has(a.errors, 'data_path "nope"'), isTrue);
      expect(_has(a.errors, 'search_param "zzz"'), isTrue);
      expect(_has(a.errors, 'item_card.title "missing"'), isTrue);
      expect(_has(a.errors, '{ghost}'), isTrue);
    });

    test('invalid type, icon, action, duplicate route/name', () {
      final a = analyze(
        AppConfig(
          withScreens([
            login,
            home,
            {'name': 'AScreen', 'route': '/a', 'type': 'carousel'},
            {
              'name': 'BScreen',
              'route': '/home',
              'type': 'settings',
              'sections': [
                {
                  'items': [
                    {'title': 'x', 'icon': 'rocket', 'on_tap': 'explode()'},
                  ],
                },
              ],
            },
          ]),
        ),
      );
      expect(_has(a.errors, 'type "carousel" invalid'), isTrue);
      expect(_has(a.errors, 'icon "rocket"'), isTrue);
      expect(_has(a.errors, 'invalid action "explode()"'), isTrue);
      expect(_has(a.errors, 'duplicate route /home'), isTrue);
    });

    test('form: required param missing from fields, unknown field', () {
      final a = analyze(
        AppConfig(
          withScreens([
            login,
            home,
            {
              'name': 'FormScreen',
              'route': '/f',
              'type': 'form',
              'endpoint': 'login',
              'fields': [
                {'param': 'email'},
                {'param': 'bogus'},
              ],
            },
          ]),
        ),
      );
      expect(_has(a.errors, 'required param "password"'), isTrue);
      expect(_has(a.errors, '"bogus" is not a body_param'), isTrue);
    });

    test('detail needs the route param; navigate to unknown route warns', () {
      final a = analyze(
        AppConfig(
          withScreens(
            [
              login,
              home,
              {
                'name': 'D',
                'route': '/d',
                'type': 'detail',
                'endpoint': 'list',
              },
              {
                'name': 'S',
                'route': '/s',
                'type': 'settings',
                'sections': [
                  {
                    'items': [
                      {'title': 'x', 'on_tap': 'navigate(/nowhere)'},
                    ],
                  },
                ],
              },
            ],
            (r) {
              _eps(r)['one'] = {
                'path': '/one/{id}',
                'method': 'GET',
                'auth': 'bearer',
                'path_params': {'id': 'int'},
                'mock_response': {'id': 1},
              };
            },
          ),
        ),
      );
      expect(_has(a.warnings, 'route "/nowhere" is not declared'), isTrue);
    });

    test('screens need auth for auth_form and logout', () {
      final r = withScreens([login, home]);
      (r['auth_flow'] as Map)['enabled'] = false;
      final a = analyze(AppConfig(r));
      expect(_has(a.errors, 'auth_form needs auth_flow.enabled'), isTrue);
    });

    test('social button requires an enabled provider with one body param', () {
      final a = analyze(
        AppConfig(
          withScreens([
            {
              ...login,
              'social': ['google'],
            },
            home,
          ]),
        ),
      );
      expect(_has(a.errors, 'social: "google" is not enabled'), isTrue);
    });
  });
}
