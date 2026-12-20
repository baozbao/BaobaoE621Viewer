import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter_e621_viewer/core/constants/pref_keys.dart';
import 'package:flutter_e621_viewer/core/theme/app_theme.dart';
import 'package:flutter_e621_viewer/core/widgets/age_gate.dart';
import 'package:flutter_e621_viewer/features/settings/providers/settings_provider.dart';

const _yes = '我已年满 18 岁，继续';
const _close = '关闭软件';

Future<ProviderContainer> _pumpGate(
  WidgetTester tester, {
  Key? gateKey,
  AppThemeVariant theme = AppThemeVariant.e621,
  VoidCallback? onCloseApp,
  VoidCallback? onContentTap,
}) async {
  tester.view.physicalSize = const Size(1080, 1920);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);

  final prefs = await SharedPreferences.getInstance();
  final container = ProviderContainer(
    overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
  );
  addTearDown(container.dispose);

  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        theme: AppTheme.of(theme),
        home: AgeGate(
          key: gateKey,
          onCloseApp: onCloseApp,
          child: Scaffold(
            body: Center(
              child: TextButton(
                onPressed: onContentTap,
                child: const Text('APP CONTENT'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return container;
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('首次启动显示 18+ 确认弹窗，背景不可点击', (tester) async {
    var contentTaps = 0;
    await _pumpGate(tester, onContentTap: () => contentTaps++);

    expect(find.text('请确认使用'), findsOneWidget);
    expect(find.text('e621 包含成人内容。'), findsOneWidget);
    expect(find.textContaining('请确认你已达到所在地区的法定年龄'), findsOneWidget);
    expect(find.textContaining('遵守当地法律与站点服务条款'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, _yes), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, _close), findsOneWidget);
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isFalse);

    await tester.tapAt(const Offset(12, 80));
    await tester.pump();
    expect(contentTaps, 0, reason: '未确认前点击遮罩不能穿透到 App 内容');
    expect(find.text('请确认使用'), findsOneWidget);
  });

  testWidgets('关闭软件调用退出且不记住选择', (tester) async {
    var closeCalls = 0;
    await _pumpGate(tester, onCloseApp: () => closeCalls++);
    final prefs = await SharedPreferences.getInstance();

    await tester.tap(find.widgetWithText(OutlinedButton, _close));
    await tester.pump();

    expect(closeCalls, 1);
    expect(find.text('请确认使用'), findsOneWidget);
    expect(prefs.getBool(PrefKeys.ageGateConfirmed), isNull);
  });

  testWidgets('勾选记住后确认：本次进入且下次启动跳过弹窗', (tester) async {
    await _pumpGate(tester);
    final prefs = await SharedPreferences.getInstance();

    await tester.tap(find.textContaining('记住我的选择'));
    await tester.pump();
    expect(tester.widget<Checkbox>(find.byType(Checkbox)).value, isTrue);

    await tester.tap(find.widgetWithText(FilledButton, _yes));
    await tester.pump();
    expect(find.text('请确认使用'), findsNothing);
    expect(find.text('APP CONTENT'), findsOneWidget);
    expect(prefs.getBool(PrefKeys.ageGateConfirmed), isTrue);

    await _pumpGate(tester, gateKey: UniqueKey());
    expect(find.text('请确认使用'), findsNothing, reason: '记住后下次启动不再询问');
    expect(find.text('APP CONTENT'), findsOneWidget);
  });

  testWidgets('不勾选记住：本次进入，下次启动仍显示', (tester) async {
    await _pumpGate(tester);
    final prefs = await SharedPreferences.getInstance();

    await tester.tap(find.widgetWithText(FilledButton, _yes));
    await tester.pump();
    expect(find.text('请确认使用'), findsNothing);
    expect(prefs.getBool(PrefKeys.ageGateConfirmed), isNull);

    await _pumpGate(tester, gateKey: UniqueKey());
    expect(find.text('请确认使用'), findsOneWidget, reason: '没记住就要重新确认');
  });

  for (final variant in AppThemeVariant.values) {
    testWidgets('弹窗跟随 ${variant.name} 主题的主色与面板色', (tester) async {
      await _pumpGate(tester, theme: variant);
      final theme = AppTheme.of(variant);

      final button = tester.widget<FilledButton>(
        find.widgetWithText(FilledButton, _yes),
      );
      expect(
        button.style?.backgroundColor?.resolve({}),
        theme.colorScheme.secondary,
      );
      expect(
        tester.widget<Dialog>(find.byType(Dialog)).backgroundColor,
        theme.colorScheme.surface,
      );
    });
  }
}
