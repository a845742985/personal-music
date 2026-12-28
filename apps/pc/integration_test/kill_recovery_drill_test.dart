// PC12 real OS process-kill recovery drill (tag write-back checkpoints A/B,
// upload rename->ingest and chunk->offset). Gated by PM_KILL_DRILL=1: without
// the variable the single test below is skipped and nothing in this file
// runs. The orchestrator is scripts/pc-kill-recovery-drill.ps1.
//
// Child process: seeds a real library, starts a real TagWriteService or
// UploadService with a checkpoint hook, writes state/ready.json and calls
// Process.killPid(Process.pid, ProcessSignal.sigterm) (TerminateProcess).
// Recover process: reopens the same SQLite/files with no hooks, records the
// raw pre-recovery state, runs recover()/recoverAndCleanup(), verifies the
// outcome, repeats the recovery and replays/applies again.

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:personal_music_pc/src/rust/frb_generated.dart';

import 'support/kill_recovery_drill_support.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  final enabled = DrillConfig.gatedOn;

  testWidgets('PC12 real OS kill recovery drill (gated by PM_KILL_DRILL)', (
    WidgetTester tester,
  ) async {
    final config = DrillConfig.fromEnvironment();
    await RustLib.init();
    final result = await drillExecute(config);
    expect(
      result['ok'],
      isTrue,
      reason:
          'kill drill ${config.scenario}/${config.phase} failed at '
          '${result['failures']}',
    );
  }, skip: !enabled);
}
