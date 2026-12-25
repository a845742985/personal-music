import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:personal_music/main.dart';

void main() {
  testWidgets('S0 probe renders without native plugin and never claims PC is connected', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(const PersonalMusicApp());
    await tester.pumpAndSettle();
    // 让 initState 里两个 MethodChannel 调用（缺失插件）的异步响应落地。
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Android 本机播放探针'), findsOneWidget);
    expect(find.text('播放此路径'), findsOneWidget);
    expect(find.textContaining('尚未连接 PC'), findsOneWidget);
    expect(find.text('通知权限（POST_NOTIFICATIONS）'), findsOneWidget);
    expect(find.text('服务内播放状态（MediaController 快照）'), findsOneWidget);

    // 页面下方（首屏外）还有播放控制与未验证声明；滚动后应能找到。
    await tester.scrollUntilVisible(
      find.text('播放控制'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('播放控制'), findsOneWidget);
  });
}
