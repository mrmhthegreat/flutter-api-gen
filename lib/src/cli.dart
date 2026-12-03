import 'dart:io';
import 'dart:isolate';

import 'package:args/command_runner.dart';
import 'package:path/path.dart' as p;

import 'config.dart';
import 'generator.dart';
import 'validator.dart';

mixin _ConfigOpt on Command<int> {
  void addConfigOpt() => argParser.addOption(
    'config',
    abbr: 'c',
    defaultsTo: 'app.yaml',
    help: 'Path to the YAML config.',
  );
}

class GenerateCommand extends Command<int> with _ConfigOpt {
  GenerateCommand() {
    addConfigOpt();
    argParser
      ..addOption('output', abbr: 'o', help: 'Override output_dir.')
      ..addFlag(
        'dry-run',
        negatable: false,
        help: 'Render and list files, write nothing.',
      )
      ..addFlag(
        'format',
        defaultsTo: true,
        help: 'Run `dart format` on the output.',
      );
  }
  @override
  String get name => 'generate';
  @override
  String get description => 'Validate the config and generate Dart files.';

  @override
  Future<int> run() async {
    final cfg = AppConfig.load(argResults!['config'] as String);
    final gen = Generator(cfg);
    final out = await gen.build();
    final dir = (argResults!['output'] as String?) ?? cfg.outputDir;
    for (final w in out.warnings) {
      stdout.writeln('  ! $w');
    }
    if (argResults!['dry-run'] as bool) {
      out.files.forEach(
        (k, v) => stdout.writeln(
          '  would write ${p.join(dir, k)}  (${v.split('\n').length} lines)',
        ),
      );
    } else {
      final files = await gen.write(
        out,
        dir,
        format: argResults!['format'] as bool,
      );
      for (final f in files) {
        stdout.writeln('  ✓ $f');
      }
    }
    final pk = out.packages.toList()..sort();
    stdout.writeln(
      '\nDependencies used by the generated code:\n  flutter pub add ${pk.join(' ')}',
    );
    return 0;
  }
}

class ValidateCommand extends Command<int> with _ConfigOpt {
  ValidateCommand() {
    addConfigOpt();
  }
  @override
  String get name => 'validate';
  @override
  String get description =>
      'Check the config without generating (exit 1 on errors).';

  @override
  Future<int> run() async {
    final cfg = AppConfig.load(argResults!['config'] as String);
    await cfg.resolveSources();
    final r = analyze(cfg);
    for (final e in r.errors) {
      stdout.writeln('  ✗ $e');
    }
    for (final w in r.warnings) {
      stdout.writeln('  ! $w');
    }
    if (r.errors.isEmpty) {
      stdout.writeln('  ✓ config is valid (${r.warnings.length} warning(s))');
    }
    return r.errors.isEmpty ? 0 : 1;
  }
}

class InitCommand extends Command<int> {
  @override
  String get name => 'init';
  @override
  String get description =>
      'Write a commented starter app.yaml in the current directory.';

  @override
  Future<int> run() async {
    final uri = await Isolate.resolvePackageUri(
      Uri.parse('package:flutter_api_gen/templates/app.starter.yaml'),
    );
    final dst = File('app.yaml');
    if (dst.existsSync()) {
      stderr.writeln('app.yaml already exists, not overwriting.');
      return 1;
    }
    File(uri!.toFilePath()).copySync(dst.path);
    stdout.writeln('  ✓ wrote app.yaml. Edit it, then run: apigen generate');
    return 0;
  }
}

class EjectCommand extends Command<int> {
  EjectCommand() {
    argParser.addOption(
      'to',
      defaultsTo: 'apigen_templates',
      help: 'Destination directory.',
    );
  }
  @override
  String get name => 'eject';
  @override
  String get description =>
      'Copy the built-in templates so you can customise them (set project.templates_dir).';

  @override
  Future<int> run() async {
    final src = Directory(await Generator.builtinTemplates());
    final dst = argResults!['to'] as String;
    var n = 0;
    for (final f
        in src
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.j2'))) {
      final out = File(p.join(dst, p.relative(f.path, from: src.path)));
      out.parent.createSync(recursive: true);
      f.copySync(out.path);
      n++;
    }
    stdout.writeln(
      '  ✓ copied $n templates to $dst/\n  Set  project.templates_dir: $dst  in your YAML. Files you keep override the built-ins; delete the ones you do not change.',
    );
    return 0;
  }
}
