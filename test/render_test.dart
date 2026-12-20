import 'dart:io';

import 'package:flutter_api_gen/flutter_api_gen.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

AppConfig _example() => AppConfig.load(p.join('example', 'app.yaml'));

void main() {
  group('rendering', () {
    test('output is deterministic', () async {
      final a = await Generator(_example()).build();
      final b = await Generator(_example()).build();
      expect(a.files.keys.toList(), equals(b.files.keys.toList()));
      for (final k in a.files.keys) {
        expect(a.files[k], equals(b.files[k]));
      }
    });

    test('plan follows feature flags', () async {
      final full = await Generator(_example()).build();
      expect(
        full.files.keys,
        containsAll([
          'models/models.dart',
          'core/api_client.dart',
          'api/api_service.dart',
          'graphql/graphql_service.dart',
          'auth/auth_repository.dart',
          'auth/auth_controller.dart',
          'ui/app_router.dart',
          'generated.dart',
          'ui/screens/login_screen.dart',
          'ui/screens/websites_list_screen.dart',
        ]),
      );
      final cfg = _example();
      (cfg.raw['generation'] as Map)['generate_screens'] = false;
      (cfg.raw['graphql'] as Map)['enabled'] = false;
      final lean = await Generator(cfg).build();
      expect(lean.files.keys.any((k) => k.startsWith('ui/')), isFalse);
      expect(lean.files.containsKey('graphql/graphql_service.dart'), isFalse);
    });

    test(
      'env references become runtime dotenv lookups; secrets never inlined',
      () async {
        final out = await Generator(_example()).build();
        final client = out.files['core/api_client.dart']!;
        expect(
          client,
          contains("dotenv.env['API_BASE_URL'] ?? 'https://api.example.com'"),
        );
        final interceptor = out.files['core/auth_interceptor.dart']!;
        expect(interceptor, contains("dotenv.env['SIGN_SECRET']"));
      },
    );

    test('model_options reach the generated models', () async {
      final cfg = _example();
      (cfg.raw['model_options'] as Map)['snake_case_to_camel'] = false;
      (cfg.raw['model_options'] as Map)['nullable_by_default'] = true;
      final models = (await Generator(
        cfg,
      ).build()).files['models/models.dart']!;
      expect(models, contains('int? total_websites;'));
    });

    test('text path parameters are percent-encoded', () async {
      final cfg = AppConfig({
        'auth_profiles': {
          'guest': {'type': 'none'},
        },
        'endpoints': {
          'getFile': {
            'path': '/files/{file-name}/v/{n}',
            'path_params': {'file-name': 'String', 'n': 'int'},
            'schema': 'String',
          },
        },
      });
      final api = (await Generator(cfg).build()).files['api/api_service.dart']!;
      expect(
        api,
        contains(r"'/files/${Uri.encodeComponent(fileName)}/v/${n}'"),
      );
    });

    test('dependency list reflects the chosen stack', () async {
      final cfg = _example();
      (cfg.raw['project'] as Map)['state_management'] = 'bloc';
      (cfg.raw['project'] as Map)['local_storage'] = 'shared_preferences';
      final out = await Generator(cfg).build();
      expect(
        out.packages,
        containsAll([
          'flutter_bloc',
          'shared_preferences',
          'go_router',
          'dio',
          'crypto',
        ]),
      );
      expect(out.packages.contains('flutter_riverpod'), isFalse);
      expect(out.packages.contains('flutter_secure_storage'), isFalse);
    });

    test('invalid config throws ConfigException with every error', () async {
      final cfg = _example();
      (cfg.raw['project'] as Map)['state_management'] = 'redux';
      (cfg.raw['endpoints'] as Map)['login'] = {'path': '/x', 'auth': 'ghost'};
      try {
        await Generator(cfg).build();
        fail('expected ConfigException');
      } on ConfigException catch (e) {
        expect(e.errors.length > 1, isTrue);
      }
    });

    test('user templates_dir overrides built-in templates', () async {
      final tmp = Directory.systemTemp.createTempSync('fg_tpl');
      try {
        File(p.join(tmp.path, 'core', 'api_exceptions.dart.j2'))
          ..createSync(recursive: true)
          ..writeAsStringSync('// custom for {{ package }}\n');
        final cfg = _example();
        (cfg.raw['project'] as Map)['templates_dir'] = tmp.path;
        final out = await Generator(cfg).build();
        expect(
          out.files['core/api_exceptions.dart'],
          equals('// custom for my_app_api\n'),
        );
        // everything else still comes from the built-ins
        expect(out.files['core/api_client.dart'], contains('class ApiClient'));
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });

    test('write() creates files', () async {
      final tmp = Directory.systemTemp.createTempSync('fg_out');
      try {
        final gen = Generator(_example());
        final out = await gen.build();
        final written = await gen.write(out, tmp.path, format: false);
        expect(written.length, out.files.length);
        expect(File(p.join(tmp.path, 'generated.dart')).existsSync(), isTrue);
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });
  });
}
