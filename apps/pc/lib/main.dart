import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:pc_core/pc_core.dart';
import 'package:personal_music_pc/app_info.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/pc_data_directory.dart';
import 'package:personal_music_pc/playback/output_device.dart';
import 'package:personal_music_pc/remote/remote_access_host.dart';
import 'package:personal_music_pc/remote/remote_access_prefs.dart';
import 'package:personal_music_pc/remote/remote_host_controller.dart';
import 'package:personal_music_pc/src/rust/frb_generated.dart';
import 'package:personal_music_pc/tag_write/tag_write_platform_frb.dart';
import 'package:personal_music_pc/update/file_update_prefs_store.dart';
import 'package:personal_music_pc/update/http_update_transport.dart';
import 'package:personal_music_pc/upload/upload_platform_frb.dart';
import 'package:pm_update/pm_update.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  final info = AppInfo.current;
  UpdateController? updateController;
  try {
    // No network request happens here: `open` only restores persisted state.
    // The first automatic check is scheduled later, after the one-time
    // disclosure has been confirmed (or never for development builds).
    final store = FileUpdatePrefsStore(
      File(p.join(defaultPcDataDirectory(), FileUpdatePrefsStore.fileName)),
    );
    updateController = await UpdateController.open(
      currentVersion: info.version,
      platform: UpdatePlatform.windowsX64,
      transport: HttpUpdateTransport(userAgent: info.userAgent),
      prefs: store,
      isDevBuild: info.isDevBuild,
    );
  } catch (_) {
    // Fail closed: playback and local library keep working; About shows that
    // update checking is unavailable in this run.
    updateController = null;
  }
  runApp(PersonalMusicPcApp(updateController: updateController));
}

/// Root widget. It owns the update controller created in [main] and disposes
/// it when the app is torn down; HomeShell never disposes an injected
/// controller (tests/other callers own theirs).
class PersonalMusicPcApp extends StatefulWidget {
  const PersonalMusicPcApp({super.key, this.updateController});

  /// Optional update controller; null (or failed init) runs with updates
  /// disabled in About. No automatic request is made when provided.
  final UpdateController? updateController;

  @override
  State<PersonalMusicPcApp> createState() => _PersonalMusicPcAppState();
}

class _PersonalMusicPcAppState extends State<PersonalMusicPcApp> {
  @override
  void dispose() {
    widget.updateController?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'personal-music PC',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2F6B5F)),
      ),
      home: HomeShell(
        outputMonitor: const FrbOutputMonitor(),
        updateController: widget.updateController,
        uploadPlatform: const FrbUploadPlatform(),
        remoteAccessFactory: _createRemoteAccessHost,
      ),
    );
  }
}

/// Production remote-access host factory: persists `remote_access.json` in the
/// PC data directory and wires the real tag write service (cover stages in
/// `<dataDir>/cover-stages`). The service stays disabled until the user
/// enables it (or a previously saved `enabled=true` is loaded).
RemoteAccessHost _createRemoteAccessHost({
  required LibraryStore store,
  required UploadService? uploadService,
  required String dataDir,
}) {
  return RemoteHostController(
    store: store,
    uploadService: uploadService,
    tagWriteService: TagWriteService(
      store: store,
      platform: const FrbTagWritePlatform(),
      coverStageDir: p.join(dataDir, 'cover-stages'),
    ),
    prefs: FileRemoteAccessPrefsStore(
      File(p.join(dataDir, FileRemoteAccessPrefsStore.fileName)),
    ),
  );
}
