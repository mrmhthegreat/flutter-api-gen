import 'dart:io';

import 'package:args/command_runner.dart';
import 'package:flutter_api_gen/flutter_api_gen.dart';

Future<void> main(List<String> args) async {
  final runner =
      CommandRunner<int>(
          'flutter_api_gen',
          'Generate a Flutter API layer from one YAML file (Jinja templates).',
        )
        ..addCommand(GenerateCommand())
        ..addCommand(ValidateCommand())
        ..addCommand(InitCommand())
        ..addCommand(EjectCommand());
  try {
    exitCode = await runner.run(args) ?? 0;
  } on UsageException catch (e) {
    stderr.writeln(e);
    exitCode = 64;
  } on ConfigException catch (e) {
    stderr.writeln(e);
    exitCode = 1;
  }
}
