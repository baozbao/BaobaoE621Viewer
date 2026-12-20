import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/settings/providers/settings_provider.dart';
import '../constants/pref_keys.dart';

/// 启动时的 18+ 内容确认弹窗。
///
/// 包在 MaterialApp.builder 里，位于路由器之上；未确认前整个 App 内容
/// 不可交互，确认后才放行。背景继续用主题本身，因此三套主题的弹窗
/// 颜色会自动一致。
class AgeGate extends ConsumerStatefulWidget {
  const AgeGate({super.key, required this.child, this.onCloseApp});

  final Widget child;

  /// 仅用于测试；默认调用系统返回键同款退出方式。
  final VoidCallback? onCloseApp;

  @override
  ConsumerState<AgeGate> createState() => _AgeGateState();
}

class _AgeGateState extends ConsumerState<AgeGate> {
  late bool _accepted;
  bool _remember = false;

  @override
  void initState() {
    super.initState();
    _accepted =
        ref
            .read(sharedPreferencesProvider)
            .getBool(PrefKeys.ageGateConfirmed) ??
        false;
  }

  void _accept() {
    if (_remember) {
      ref
          .read(sharedPreferencesProvider)
          .setBool(PrefKeys.ageGateConfirmed, true);
    }
    setState(() => _accepted = true);
  }

  void _closeApp() {
    final onCloseApp = widget.onCloseApp;
    if (onCloseApp != null) {
      onCloseApp();
    } else {
      SystemNavigator.pop();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final scrim = Colors.black.withValues(alpha: dark ? 0.62 : 0.44);

    // 确认前后都保持同一个 Stack 结构：只切换吸收点击/语义和遮罩层。
    // 不要在确认后换成直接 return child，否则 Navigator 会换位置重新挂载。
    return Stack(
      fit: StackFit.expand,
      children: [
        // 未确认前既不能点到底下内容，也不让读屏读到被挡住的页面。
        ExcludeSemantics(
          excluding: !_accepted,
          child: AbsorbPointer(absorbing: !_accepted, child: widget.child),
        ),
        if (!_accepted) ...[
          Positioned.fill(
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: ColoredBox(color: scrim),
            ),
          ),
          Positioned.fill(
            child: SafeArea(
              child: Center(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.all(24),
                  child: _AgeGateDialog(
                    remember: _remember,
                    onRememberChanged: (value) =>
                        setState(() => _remember = value),
                    onAccept: _accept,
                    onCloseApp: _closeApp,
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _AgeGateDialog extends StatelessWidget {
  const _AgeGateDialog({
    required this.remember,
    required this.onRememberChanged,
    required this.onAccept,
    required this.onCloseApp,
  });

  final bool remember;
  final ValueChanged<bool> onRememberChanged;
  final VoidCallback onAccept;
  final VoidCallback onCloseApp;

  static const _onAccent = Color(0xFF1A1200);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final muted = cs.onSurface.withValues(alpha: 0.62);

    return Semantics(
      scopesRoute: true,
      namesRoute: true,
      explicitChildNodes: true,
      label: '请确认使用',
      child: Dialog(
        // 外层 SingleChildScrollView 已经留了 24 的左右边距。
        insetPadding: EdgeInsets.zero,
        backgroundColor: cs.surface,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: cs.onSurface.withValues(alpha: 0.10)),
        ),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          // Dialog 默认只到最小宽度，不强制撑满会让中文多折一行。
          child: SizedBox(
            width: double.infinity,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 48,
                      height: 48,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: cs.secondary,
                        shape: BoxShape.circle,
                      ),
                      child: const Text(
                        '18+',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          height: 1,
                          color: _onAccent,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    '请确认使用',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontSize: 20,
                      fontWeight: FontWeight.w700,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'e621 包含成人内容。',
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.45,
                      fontWeight: FontWeight.w600,
                      color: cs.onSurface,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '请确认你已达到所在地区的法定年龄，并遵守当地法律与站点服务条款。',
                    style: TextStyle(
                      fontSize: 14.5,
                      height: 1.45,
                      color: cs.onSurface.withValues(alpha: 0.90),
                    ),
                  ),
                  const SizedBox(height: 18),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: cs.secondary,
                      foregroundColor: _onAccent,
                      minimumSize: const Size.fromHeight(48),
                      padding: const EdgeInsets.symmetric(horizontal: 18),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: onAccept,
                    child: const Text('我已年满 18 岁，继续'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: cs.onSurface,
                      side: BorderSide(
                        color: cs.onSurface.withValues(alpha: 0.24),
                      ),
                      minimumSize: const Size.fromHeight(43),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                    onPressed: onCloseApp,
                    child: const Text('关闭软件'),
                  ),
                  const SizedBox(height: 10),
                  InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => onRememberChanged(!remember),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 36,
                            height: 36,
                            child: Checkbox(
                              value: remember,
                              onChanged: (value) =>
                                  onRememberChanged(value ?? false),
                              activeColor: cs.secondary,
                              checkColor: _onAccent,
                              side: BorderSide(
                                color: cs.onSurface.withValues(alpha: 0.45),
                                width: 1.6,
                              ),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(4),
                              ),
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.compact,
                            ),
                          ),
                          const SizedBox(width: 3),
                          Expanded(
                            child: Text.rich(
                              TextSpan(
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.onSurface,
                                ),
                                children: [
                                  const TextSpan(text: '记住我的选择'),
                                  TextSpan(
                                    text: '（下次启动不再提示）',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      color: muted,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
