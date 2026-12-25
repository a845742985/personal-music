import 'package:material_ui/material_ui.dart';

import 'playback_probe_page.dart';

void main() {
  runApp(const PersonalMusicApp());
}

class PersonalMusicApp extends StatelessWidget {
  const PersonalMusicApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'personal-music S0',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2F6B5F)),
      ),
      home: const PlaybackProbePage(),
    );
  }
}
