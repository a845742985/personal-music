import 'dart:io';

import 'package:pc_core/pc_core.dart';

Future<void> main(List<String> arguments) async {
  final CliParseResult parsed;
  try {
    parsed = ServiceConfig.parseArgs(arguments);
  } on ConfigException catch (error) {
    stderr.writeln('pc_core: ${error.message}');
    stderr.writeln('Run with --help for usage.');
    exitCode = 64;
    return;
  }

  switch (parsed) {
    case CliShowHelp(:final usage):
      stdout.write(usage);
      return;
    case CliRunConfig(:final config):
      await _run(config);
      return;
  }
}

Future<void> _run(ServiceConfig config) async {
  final server = PcCoreServer(config: config);
  try {
    await server.start();
  } on MediaException catch (error) {
    stderr.writeln('pc_core: ${error.message}');
    exitCode = 66;
    return;
  } on SocketException {
    stderr.writeln('pc_core: could not bind the requested address and port.');
    exitCode = 1;
    return;
  } catch (_) {
    stderr.writeln('pc_core: failed to start.');
    exitCode = 1;
    return;
  }

  try {
    await ProcessSignal.sigint.watch().first;
  } catch (_) {
    // If signal watching is unavailable, fall through and close the server.
  } finally {
    await server.close();
  }
}
