// Guards "can this be released to pub.dev?" so a bad tag fails here, not in CI at publish time.
import 'dart:io';

import 'package:test/test.dart';
import 'package:yaml/yaml.dart';

void main() {
  final pubspec = loadYaml(File('pubspec.yaml').readAsStringSync()) as YamlMap;

  group('pub.dev readiness', () {
    test('name, description and topics follow pub.dev rules', () {
      expect(
        RegExp(r'^[a-z][a-z0-9_]*$').hasMatch(pubspec['name'] as String),
        isTrue,
      );
      final d = pubspec['description'] as String;
      expect(d.length >= 60 && d.length <= 180, isTrue);
      expect((pubspec['topics'] as YamlList).length <= 5, isTrue);
      expect(pubspec['repository'], startsWith('https://github.com/'));
    });

    test('executable maps to an existing bin file', () {
      final exes = pubspec['executables'] as YamlMap;
      for (final name in exes.keys) {
        expect(File('bin/$name.dart').existsSync(), isTrue);
      }
    });

    test('required package files exist', () {
      for (final f in [
        'LICENSE',
        'README.md',
        'CHANGELOG.md',
        'example/app.yaml',
      ]) {
        expect(File(f).existsSync(), isTrue);
      }
    });

    test('CHANGELOG has a section for the current version', () {
      final v = pubspec['version'];
      expect(
        RegExp(
          '^## $v\\b',
          multiLine: true,
        ).hasMatch(File('CHANGELOG.md').readAsStringSync()),
        isTrue,
      );
    });

    test('built-in templates ship inside lib/ (resolved via package URI)', () {
      expect(File('lib/templates/app.starter.yaml').existsSync(), isTrue);
      expect(
        File('lib/templates/core/api_client.dart.j2').existsSync(),
        isTrue,
      );
    });

    test(
      '.pubignore keeps test harness and CI out of the published package',
      () {
        final ignore = File('.pubignore').readAsStringSync();
        for (final p in [
          '.github/',
          'test/stubs/',
          'test/consumer/',
          'tool/',
        ]) {
          expect(ignore, contains(p));
        }
        expect(ignore, contains('pubspec_overrides.yaml'));
      },
    );
  });
}
