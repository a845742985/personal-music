// The original content is temporarily commented out to allow generating a self-contained demo - feel free to uncomment later.

// import 'package:material_ui/material_ui.dart';
//
// void main() {
//   runApp(const PersonalMusicPcApp());
// }
//
// /// S0 Windows 空壳：只占位，尚未接入 Rust/WASAPI 音频（S0-04）。
// class PersonalMusicPcApp extends StatelessWidget {
//   const PersonalMusicPcApp({super.key});
//
//   @override
//   Widget build(BuildContext context) {
//     return MaterialApp(
//       title: 'personal-music PC (S0 shell)',
//       debugShowCheckedModeBanner: false,
//       theme: ThemeData(
//         colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF2F6B5F)),
//       ),
//       home: const Scaffold(
//         body: Center(
//           child: Padding(
//             padding: EdgeInsets.all(24),
//             child: Column(
//               mainAxisSize: MainAxisSize.min,
//               children: <Widget>[
//                 Text(
//                   'personal-music · Windows 桌面壳（S0 占位）',
//                   textAlign: TextAlign.center,
//                   style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600),
//                 ),
//                 SizedBox(height: 12),
//                 Text(
//                   'S0-04 的 Rust 解码与 WASAPI 输出尚未接线；本壳没有任何播放能力，也不代表 Android 端已连接。',
//                   textAlign: TextAlign.center,
//                 ),
//                 SizedBox(height: 8),
//                 Text(
//                   '本轮环境缺少 MSVC/Visual Studio，Windows 构建未执行、未验证。',
//                   textAlign: TextAlign.center,
//                 ),
//               ],
//             ),
//           ),
//         ),
//       ),
//     );
//   }
// }
//

import 'package:material_ui/material_ui.dart';
import 'package:personal_music_pc/src/rust/api/simple.dart';
import 'package:personal_music_pc/src/rust/frb_generated.dart';

Future<void> main() async {
  await RustLib.init();
  runApp(const MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      home: Scaffold(
        appBar: AppBar(title: const Text('flutter_rust_bridge quickstart')),
        body: Center(
          child: Text(
            'Action: Call Rust `greet("Tom")`\nResult: `${greet(name: "Tom")}`',
          ),
        ),
      ),
    );
  }
}
