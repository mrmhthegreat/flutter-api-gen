import 'dart:io';

import 'package:flutter_api_gen/flutter_api_gen.dart';
import 'package:path/path.dart' as p;
import 'package:test/test.dart';

final _root = Directory.current.path;
final _bin = p.join(_root, 'bin', 'apigen.dart');

Future<ProcessResult> _cli(List<String> args, {String? cwd}) => Process.run(
  Platform.resolvedExecutable,
  ['run', _bin, ...args],
  workingDirectory: cwd ?? _root,
);

void main() {
  group('CLI', () {
    test('validate: exit 0 on the example', () async {
      final r = await _cli([
        'validate',
        '-c',
        p.join(_root, 'example', 'app.yaml'),
      ]);
      expect(r.exitCode, 0);
      expect('${r.stdout}', contains('config is valid'));
    });

    test(
      'validate: exit 1 and every error listed for a broken config',
      () async {
        final tmp = Directory.systemTemp.createTempSync('fg_cli');
        try {
          final f = File(p.join(tmp.path, 'app.yaml'))
            ..writeAsStringSync('''
name: x
project: { state_management: redux }
auth_profiles: { guest: { type: none } }
endpoints:
  a: { path: "/a/{id}", auth: ghost, generation_mode: live }
''');
          final r = await _cli(['validate', '-c', f.path]);
          expect(r.exitCode, 1);
          final out = '${r.stdout}';
          expect(out, contains('state_management'));
          expect(out, contains('auth "ghost"'));
          expect(out, contains('live is not supported'));
          expect(out, contains('path_params.id'));
        } finally {
          tmp.deleteSync(recursive: true);
        }
      },
    );

    test('generate --dry-run lists files and writes nothing', () async {
      final tmp = Directory.systemTemp.createTempSync('fg_cli');
      try {
        final r = await _cli([
          'generate',
          '-c',
          p.join(_root, 'example', 'app.yaml'),
          '-o',
          tmp.path,
          '--dry-run',
        ]);
        expect(r.exitCode, 0);
        expect('${r.stdout}', contains('would write'));
        expect(tmp.listSync(), isEmpty);
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });

    test('generate writes files and prints the dependency list', () async {
      final tmp = Directory.systemTemp.createTempSync('fg_cli');
      try {
        final r = await _cli([
          'generate',
          '-c',
          p.join(_root, 'example', 'app.yaml'),
          '-o',
          tmp.path,
          '--no-format',
        ]);
        expect(r.exitCode, 0);
        expect(File(p.join(tmp.path, 'generated.dart')).existsSync(), isTrue);
        expect('${r.stdout}', contains('flutter pub add'));
      } finally {
        tmp.deleteSync(recursive: true);
      }
    });

    test(
      'init writes a starter config that validates, and refuses to overwrite',
      () async {
        final tmp = Directory.systemTemp.createTempSync('fg_cli');
        try {
          expect((await _cli(['init'], cwd: tmp.path)).exitCode, 0);
          final cfg = File(p.join(tmp.path, 'app.yaml'));
          expect(cfg.existsSync(), isTrue);
          expect((await _cli(['init'], cwd: tmp.path)).exitCode, 1);
          // a brand-new user must be able to validate and generate straight away
          final v = await _cli(['validate', '-c', cfg.path], cwd: tmp.path);
          expect('${v.stdout}', contains('config is valid'));
          expect(v.exitCode, 0);
          final g = await _cli([
            'generate',
            '-c',
            cfg.path,
            '-o',
            p.join(tmp.path, 'out'),
            '--no-format',
          ], cwd: tmp.path);
          expect(g.exitCode, 0);
          expect(
            File(
              p.join(
                tmp.path,
                'out',
                'ui',
                'screens',
                'websites_list_screen.dart',
              ),
            ).existsSync(),
            isTrue,
          );
        } finally {
          tmp.deleteSync(recursive: true);
        }
      },
    );

    test(
      'eject: ejected templates reproduce the built-in output exactly',
      () async {
        final tmp = Directory.systemTemp.createTempSync('fg_cli');
        try {
          final to = p.join(tmp.path, 'tpl');
          final r = await _cli(['eject', '--to', to]);
          expect(r.exitCode, 0);
          expect(
            File(p.join(to, 'core', 'api_client.dart.j2')).existsSync(),
            isTrue,
          );

          final base = await Generator(
            AppConfig.load(p.join(_root, 'example', 'app.yaml')),
          ).build();
          final cfg = AppConfig.load(p.join(_root, 'example', 'app.yaml'));
          (cfg.raw['project'] as Map)['templates_dir'] = to;
          final ejected = await Generator(cfg).build();
          for (final k in base.files.keys) {
            expect(ejected.files[k], equals(base.files[k]));
          }
        } finally {
          tmp.deleteSync(recursive: true);
        }
      },
    );
  });
}
