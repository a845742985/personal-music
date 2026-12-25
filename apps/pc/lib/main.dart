import 'package:material_ui/material_ui.dart';
import 'package:personal_music_pc/home_shell.dart';
import 'package:personal_music_pc/playback/output_device.dart';
import 'package:personal_music_pc/src/rust/frb_generated.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await RustLib.init();
  runApp(const PersonalMusicPcApp());
}

class PersonalMusicPcApp extends StatelessWidget {
  const PersonalMusicPcApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'personal-music PC',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2F6B5F)),
      ),
      home: const HomeShell(outputMonitor: FrbOutputMonitor()),
    );
  }
}
