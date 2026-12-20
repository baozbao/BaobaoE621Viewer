import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// Local blacklist feedback; deliberately contains no media widget or URL.
class BlockedPostPlaceholder extends StatelessWidget {
  final bool compact;
  final bool invalidRules;

  const BlockedPostPlaceholder({
    super.key,
    this.compact = false,
    this.invalidRules = false,
  });

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurface.withAlpha(140);
    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.visibility_off_outlined,
              size: compact ? 28 : 48,
              color: color,
            ),
            SizedBox(height: compact ? 4 : 8),
            Text(
              invalidRules ? '黑名单规则需要修正' : '已被黑名单屏蔽',
              style: TextStyle(color: color, fontSize: compact ? 10 : 14),
            ),
            if (!compact) ...[
              const SizedBox(height: 8),
              Text(
                invalidRules ? '另有无法识别的旧规则未生效，可在设置中修正' : '可在设置中检查或修改黑名单规则',
                style: TextStyle(color: color, fontSize: 12),
              ),
              if (GoRouter.maybeOf(context) != null)
                TextButton(
                  onPressed: () => context.push('/settings/blacklist'),
                  child: const Text('编辑黑名单'),
                ),
            ],
          ],
        ),
      ),
    );
  }
}
