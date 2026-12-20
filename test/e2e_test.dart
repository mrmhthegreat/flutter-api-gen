// End-to-end: generate for many configuration combinations and COMPILE the
// result (dart analyze) inside test/consumer, which depends on real `dio` and
// `crypto` plus API stubs for the Flutter-only packages (test/stubs).
import 'dart:io';

import 'package:flutter_api_gen/flutter_api_gen.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final _root = Directory.current.path;
final _consumer = p.join(_root, 'test', 'consumer');
final _out = p.join(_consumer, 'lib', 'generated');

Future<ProcessResult> _dart(List<String> args) =>
    Process.run(Platform.resolvedExecutable, args, workingDirectory: _consumer);

Future<void>? _pubGet;
Future<void> _ensurePubGet() => _pubGet ??= () async {
  final offline = Platform.environment['APIGEN_OFFLINE'] == '1';
  final r = await _dart(['pub', 'get', if (offline) '--offline']);
  if (r.exitCode != 0) {
    throw StateError('pub get failed:\n${r.stdout}\n${r.stderr}');
  }
}();

AppConfig _example([void Function(Json raw)? mutate]) {
  final cfg = AppConfig.load(p.join(_root, 'example', 'app.yaml'));
  mutate?.call(cfg.raw);
  return cfg;
}

Future<String> _generateAndAnalyze(AppConfig cfg, {bool format = false}) async {
  await _ensurePubGet();
  final gen = Generator(cfg);
  final out = await gen.build();
  final dir = Directory(_out);
  if (dir.existsSync()) dir.deleteSync(recursive: true);
  await gen.write(out, _out, format: format);
  final r = await _dart(['analyze', '--fatal-warnings', 'lib']);
  return '${r.stdout}${r.stderr}'.trim();
}

void _noIssues(String report) {
  expect(report, contains('No issues found'));
}

void main() {
  group('generated code compiles', () {
    test(
      'default: riverpod + go_router + secure_storage + graphql + screens (formatted)',
      () async {
        _noIssues(await _generateAndAnalyze(_example(), format: true));
      },
    );

    test(
      'runtime: generated client behaves correctly against a local HTTP server',
      () async {
        _noIssues(await _generateAndAnalyze(_example()));
        final r = await _dart(['run', 'tool/smoke.dart']);
        final out = '${r.stdout}${r.stderr}';
        expect(out, contains('smoke: all checks passed'));
        expect(r.exitCode, 0);
      },
    );

    test('the starter written by `apigen init`', () async {
      final cfg = AppConfig.load(
        p.join(_root, 'lib', 'templates', 'app.starter.yaml'),
      );
      _noIssues(await _generateAndAnalyze(cfg));
    });

    test('bloc + shared_preferences', () async {
      _noIssues(
        await _generateAndAnalyze(
          _example((r) {
            (r['project'] as Map)['state_management'] = 'bloc';
            (r['project'] as Map)['local_storage'] = 'shared_preferences';
          }),
        ),
      );
    });

    test('getx (state + routing)', () async {
      _noIssues(
        await _generateAndAnalyze(
          _example((r) {
            (r['project'] as Map)['state_management'] = 'getx';
          }),
        ),
      );
    });

    test('provider + getx routing', () async {
      _noIssues(
        await _generateAndAnalyze(
          _example((r) {
            (r['project'] as Map)['state_management'] = 'provider';
            (r['project'] as Map)['routing'] = 'getx';
          }),
        ),
      );
    });

    test('auth guard disabled', () async {
      _noIssues(
        await _generateAndAnalyze(
          _example((r) {
            (r['auth_flow'] as Map)['redirect_if_not_authenticated'] = false;
          }),
        ),
      );
    });

    test('api only: no auth, no screens, no graphql, no importers', () async {
      _noIssues(
        await _generateAndAnalyze(
          _example((r) {
            (r['auth_flow'] as Map)['enabled'] = false;
            (r['generation'] as Map)['generate_screens'] = false;
            (r['graphql'] as Map)['enabled'] = false;
            (r['api_sources'] as Map)['openapi'] = {'enabled': false};
            (r['api_sources'] as Map)['postman'] = {'enabled': false};
          }),
        ),
      );
    });

    test('awkward but valid specs (name clashes, DateTime/File lists, '
        'shared exceptions)', () async {
      final cfg = AppConfig({
        'name': 'tricky',
        'auth_profiles': {
          'guest': {'type': 'none'},
        },
        'error_handling': {
          '422': {'exception': 'ServerException', 'errors_path': 'errors'},
          '500': {'exception': 'ServerException'},
          '503': {
            'exception': 'ServerException',
            'retry_after_path': 'retry_after',
          },
        },
        'api_sources': {
          'openapi': {
            'enabled': true,
            'source': p.join(_root, 'test', 'fixtures', 'tricky.openapi.yaml'),
          },
        },
        'graphql': {
          'enabled': true,
          'endpoint': '/graphql',
          'operations': {
            'createItem': {
              'document':
                  r'mutation M($data: ItemInput!) { create(data: $data) { id } }',
            },
          },
        },
        'endpoints': {
          'bookings': {
            'path': '/bookings',
            'method': 'POST',
            'query_params': {'since': 'DateTime?', 'res': 'String'},
            'body_params': {
              'when': 'DateTime',
              'days': 'List<DateTime>',
              'photos': 'List<File>',
            },
            'mock_response': <String, Object?>{},
          },
          'switch': {'path': '/s', 'method': 'POST'},
        },
      });
      _noIssues(await _generateAndAnalyze(cfg));
    });

    test('graphql only', () async {
      _noIssues(
        await _generateAndAnalyze(
          _example((r) {
            (r['auth_flow'] as Map)['enabled'] = false;
            (r['generation'] as Map)['generate_screens'] = false;
            (r['api_sources'] as Map)['openapi'] = {'enabled': false};
            (r['api_sources'] as Map)['postman'] = {'enabled': false};
            r['endpoints'] = <String, Object?>{};
          }),
        ),
      );
    });
  });
}
