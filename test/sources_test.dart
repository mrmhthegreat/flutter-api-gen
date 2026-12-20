import 'dart:io';

import 'package:flutter_api_gen/src/config.dart';
import 'package:flutter_api_gen/src/project.dart';
import 'package:flutter_api_gen/src/issues.dart';
import 'package:flutter_api_gen/src/schema.dart';
import 'package:flutter_api_gen/src/sources/graphql.dart';
import 'package:flutter_api_gen/src/sources/openapi.dart';
import 'package:flutter_api_gen/src/sources/postman.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

Future<Json> _doc(String name) async =>
    ((await loadDocument(p.join('example', 'docs', name), '.'))! as Map)
        .cast<String, Object?>();

void main() {
  group('OpenAPI import', () {
    test('imports tagged operations with types, auth and schemas', () async {
      final w = <String>[];
      final eps = importOpenApi(
        await _doc('openapi.yaml'),
        includeTags: ['websites'],
        profiles: {'guest', 'bearer'},
        warnings: w,
      );
      expect(
        eps.keys,
        containsAll([
          'listWebsites',
          'createWebsite',
          'getWebsiteById',
          'deleteWebsite',
        ]),
      );
      expect(eps.containsKey('health'), isFalse);

      final list = eps['listWebsites']!;
      expect(list['auth'], 'bearer');
      expect(
        list['query_params'],
        equals({'limit': 'int?', 'page': 'int?', 'search': 'String?'}),
      );

      final create = eps['createWebsite']!;
      expect(
        create['body_params'],
        equals({'name': 'String', 'url': 'String', 'description': 'String?'}),
      );

      // path-level parameters apply to every method on that path
      expect(eps['getWebsiteById']!['path_params'], equals({'id': 'int'}));
      expect(eps['deleteWebsite']!.containsKey('schema'), isFalse); // 204

      // $ref resolved; optional props nullable; date-time -> DateTime
      final page = list['schema']! as Map;
      final item = ((page['data']! as List).single as Map);
      expect(item['id'], 'int');
      expect(item['status'], 'String?');
      expect(item['created_at'], 'DateTime?');
    });

    test(
      'without tag filter imports everything; public operation is guest',
      () async {
        final eps = importOpenApi(
          await _doc('openapi.yaml'),
          profiles: {'guest', 'bearer'},
          warnings: [],
        );
        expect(eps['health']!['auth'], 'guest');
      },
    );

    test('exclude_operations and auth_map', () async {
      final eps = importOpenApi(
        await _doc('openapi.yaml'),
        excludeOperations: ['health'],
        authMap: {'BearerAuth': 'api_key'},
        profiles: {'api_key', 'guest'},
        warnings: [],
      );
      expect(eps.containsKey('health'), isFalse);
      expect(eps['listWebsites']!['auth'], 'api_key');
    });

    test(
      'allOf, nullable unions, JSON media types and header params',
      () async {
        final w = <String>[];
        final doc = await loadDocument(
          p.join('test', 'fixtures', 'tricky.openapi.yaml'),
          '.',
        );
        final eps = importOpenApi(
          (doc! as Map).cast<String, Object?>(),
          profiles: {'guest'},
          warnings: w,
        );
        final user = eps['updateUser']!['schema']! as Map;
        expect(user['status'], 'String'); // allOf around one enum
        expect(user['nickname'], 'String?'); // anyOf: [string, null]
        expect(user['age'], 'int?'); // type: [integer, null]
        // properties next to allOf are kept, in responses and request bodies
        expect(
          eps['getAdmin']!['schema'],
          equals({'id': 'int', 'level': 'int?'}),
        );
        expect(
          eps['makeAdmin']!['body_params'],
          equals({'id': 'int', 'level': 'int?'}),
        );
        expect(w, contains(contains('needs the header "X-Trace"')));
      },
    );

    test('external \$ref is reported instead of silently dropped', () {
      final w = <String>[];
      importOpenApi({
        'paths': {
          '/a': {
            'get': {
              'responses': {
                '200': {
                  'content': {
                    'application/json': {
                      'schema': {r'$ref': 'other.yaml#/A'},
                    },
                  },
                },
              },
            },
          },
        },
      }, warnings: w);
      expect(w.single, contains('other.yaml#/A'));
    });

    test('Swagger 2.0 document', () {
      final eps = importOpenApi({
        'swagger': '2.0',
        'paths': {
          '/pets/{id}': {
            'put': {
              'operationId': 'updatePet',
              'parameters': [
                {
                  'name': 'id',
                  'in': 'path',
                  'required': true,
                  'type': 'integer',
                },
                {
                  'name': 'photo',
                  'in': 'formData',
                  'type': 'file',
                  'required': true,
                },
                {'name': 'note', 'in': 'formData', 'type': 'string'},
              ],
              'responses': {
                '200': {
                  'schema': {
                    'type': 'object',
                    'required': ['id'],
                    'properties': {
                      'id': {'type': 'integer'},
                    },
                  },
                },
              },
            },
          },
        },
      }, warnings: []);
      final e = eps['updatePet']!;
      expect(e['path_params'], equals({'id': 'int'}));
      expect(e['body_params'], equals({'photo': 'File', 'note': 'String?'}));
      expect(e['method'], 'PUT');
    });

    test('recursive schemas terminate', () {
      final eps = importOpenApi({
        'openapi': '3.0.0',
        'components': {
          'schemas': {
            'Node': {
              'type': 'object',
              'properties': {
                'child': {r'$ref': '#/components/schemas/Node'},
              },
            },
          },
        },
        'paths': {
          '/n': {
            'get': {
              'operationId': 'n',
              'responses': {
                '200': {
                  'content': {
                    'application/json': {
                      'schema': {r'$ref': '#/components/schemas/Node'},
                    },
                  },
                },
              },
            },
          },
        },
      }, warnings: []);
      expect(eps['n']!['schema'], isNotNull);
    });
  });

  group('Postman import', () {
    test('requests, folders, env vars, bodies and example responses', () async {
      final w = <String>[];
      final eps = importPostman(
        await _doc('my_api.postman_collection.json'),
        environment: await _doc('dev.postman_environment.json'),
        profiles: {'guest', 'bearer'},
        warnings: w,
      );
      expect(eps.keys.toList(), equals(['getSettings', 'updateSettings']));
      final g = eps['getSettings']!;
      expect(g['path'], '/api/settings');
      expect(g['query_params'], equals({'lang': 'String?'}));
      expect(g['auth'], 'bearer'); // inherited from collection
      expect(
        g['mock_response'],
        equals({'theme': 'dark', 'notifications': true}),
      );
      final u = eps['updateSettings']!;
      expect(u['method'], 'PUT');
      expect(
        u['body_params'],
        equals({'theme': 'String', 'notifications': 'bool'}),
      );
    });

    test('name collisions get a numeric suffix', () {
      final col = {
        'item': [
          {
            'name': 'Ping',
            'request': {
              'method': 'GET',
              'url': {
                'path': ['a'],
              },
            },
          },
          {
            'name': 'Ping',
            'request': {
              'method': 'GET',
              'url': {
                'path': ['b'],
              },
            },
          },
        ],
      };
      final eps = importPostman(col, warnings: []);
      expect(eps.keys.toList(), equals(['ping', 'ping2']));
    });
  });

  group('GraphQL', () {
    final sdl = parseSdl(
      File('example/docs/schema.graphql').readAsStringSync(),
    );

    test('parses SDL', () {
      expect(
        sdl.objects.keys,
        containsAll([
          'User',
          'Website',
          'Query',
          'Mutation',
          'CreateWebsiteInput',
        ]),
      );
      expect(sdl.enums, contains('Status'));
      expect(sdl.scalars, contains('DateTime'));
    });

    test('types a response from the selection set', () {
      final op = parseOperation(r'''
        query GetUserDashboard($limit: Int = 10) {
          me { id name email }
          websites(limit: $limit) { id name url status createdAt }
        }''');
      expect(op.variables.single.defaultLiteral, '10');
      final sb = SchemaBuilder();
      final schema = responseSchema(op, sdl, 'getUserDashboard', []);
      final r = sb.fromSchema('GetUserDashboardData', schema, access: 'data');
      expect(r.dartType, 'GetUserDashboardData');
      final me = sb.models['GetUserDashboardDataMe']!.fields;
      expect(
        me.firstWhere((f) => f.name == 'email').nullable,
        isTrue,
      ); // String (nullable in SDL)
      expect(
        me.firstWhere((f) => f.name == 'name').nullable,
        isFalse,
      ); // String!
      final ws =
          sb.models['GetUserDashboardDataWebsitesItem'] ??
          sb.models['GetUserDashboardDataWebsites'];
      expect(ws, isNotNull);
      expect(
        ws!.fields.firstWhere((f) => f.name == 'createdAt').type,
        'DateTime',
      );
      expect(
        ws.fields.firstWhere((f) => f.name == 'status').type,
        'String',
      ); // enum
    });

    test('variable signature: defaults, required and input objects', () {
      final op = parseOperation(
        r'mutation M($input: CreateWebsiteInput!, $n: Int = 3, $q: String) { createWebsite(input: $input) { id } }',
      );
      final spec = GqlOpSpec('m', op.kind, 'bearer', 'doc', op.variables, sdl);
      expect(
        spec.signature,
        '{required Map<String, dynamic> input, int n = 3, String? q}',
      );
      expect(spec.variablesExpr, contains("if (q != null) 'q': q"));
    });

    test('unknown field is a clear error', () {
      final op = parseOperation('query { me { nope } }');
      expect(
        () => responseSchema(op, sdl, 'x', []),
        throwsA(isA<FormatException>()),
      );
    });

    test('named fragments degrade to Map with a warning', () {
      final op = parseOperation('query { me { ...UserBits } }');
      final w = <String>[];
      responseSchema(op, sdl, 'x', w);
      expect(w.single, contains('named fragment'));
    });

    test('subscriptions are rejected', () {
      expect(
        () => parseOperation('subscription { me { id } }'),
        throwsA(isA<FormatException>()),
      );
    });
  });

  group('source merging', () {
    test(
      'manual endpoints override imported keys; enabled:false drops',
      () async {
        final cfg = AppConfig.load('example/app.yaml');
        cfg.raw['endpoints'] = <String, Object?>{
          'listWebsites': {'auth': 'guest'},
          'deleteWebsite': {'enabled': false},
          'ping': {'path': '/ping', 'method': 'GET', 'auth': 'guest'},
        };
        await cfg.resolveSources();
        final eps = cfg.endpoints;
        expect((eps['listWebsites']! as Map)['auth'], 'guest'); // overridden
        expect(
          (eps['listWebsites']! as Map)['path'],
          '/api/websites',
        ); // kept from OpenAPI
        expect(eps.containsKey('deleteWebsite'), isFalse);
        expect(eps.containsKey('ping'), isTrue);
        expect(eps.containsKey('getSettings'), isTrue); // from Postman
      },
    );

    test('missing source file is a clear error', () async {
      final cfg = AppConfig.load('example/app.yaml');
      (cfg.raw['api_sources'] as Map)['openapi'] = {
        'enabled': true,
        'source': './nope.yaml',
      };
      try {
        await cfg.resolveSources();
        fail('expected ConfigException');
      } on ConfigException catch (e) {
        expect(e.errors.single, contains('nope.yaml'));
      }
    });
  });

  test('Project builds typed GraphQL ops from the example', () async {
    final cfg = AppConfig.load('example/app.yaml');
    await cfg.resolveSources();
    final is_ = Issues();
    final prj = Project.build(cfg, is_);
    expect(is_.errors, isEmpty);
    expect(
      prj.gqlOps.map((o) => o.spec.name).toList(),
      equals(['getUserDashboard', 'createWebsiteMutation']),
    );
  });
}
