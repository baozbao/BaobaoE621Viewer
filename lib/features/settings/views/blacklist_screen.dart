import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../providers/settings_provider.dart';
import '../../../core/constants/strings.dart';
import '../../../core/blacklist/blacklist_rules.dart';
import '../providers/blacklist_provider.dart';

class BlacklistScreen extends ConsumerStatefulWidget {
  const BlacklistScreen({super.key});

  @override
  ConsumerState<BlacklistScreen> createState() => _BlacklistScreenState();
}

class _BlacklistScreenState extends ConsumerState<BlacklistScreen> {
  final TextEditingController _textController = TextEditingController();

  /// e621 官网默认屏蔽集（新用户默认黑名单）。
  static const _preset = [
    'gore',
    'scat',
    'watersports',
    'young -rating:s',
    'loli',
    'shota',
  ];

  @override
  void dispose() {
    _textController.dispose();
    super.dispose();
  }

  /// Preserve spaces and negative tokens inside each compound rule.
  Iterable<String> _split(String raw) =>
      raw.split(RegExp(r'\r?\n')).where((s) => s.trim().isNotEmpty);

  void _showAddDialog() {
    _textController.clear();
    String? error;
    showDialog<void>(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDialogState) => AlertDialog(
            title: const Text('添加黑名单规则'),
            content: TextField(
              controller: _textController,
              autofocus: true,
              minLines: 3,
              maxLines: 6,
              decoration: InputDecoration(
                hintText: '每行一条规则，例如：\ngore\nyoung -rating:s\n~tag_a ~tag_b',
                helperText: '普通条件须全部满足，~条件至少满足一个；多行满足任一行即屏蔽。',
                helperMaxLines: 3,
                errorText: error,
                errorMaxLines: 5,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text(Strings.cancel),
              ),
              ElevatedButton(
                onPressed: () {
                  final tags = _split(_textController.text).toList();
                  if (tags.isNotEmpty) {
                    final problem = ref
                        .read(settingsProvider.notifier)
                        .addBlacklistTags(tags);
                    if (problem != null) {
                      setDialogState(() => error = problem);
                      return;
                    }
                  }
                  Navigator.of(ctx).pop();
                },
                child: const Text(Strings.add),
              ),
            ],
          ),
        );
      },
    );
  }

  void _importPreset() {
    ref.read(settingsProvider.notifier).addBlacklistTags(_preset);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text(Strings.blacklistPresetImported),
          duration: Duration(seconds: 1),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final tags = ref.watch(settingsProvider).blacklistedTags;
    final issues = ref.watch(blacklistMatcherProvider).issues;

    return Scaffold(
      appBar: AppBar(
        title: const Text(Strings.blacklistTitle),
        actions: [
          IconButton(
            icon: const Icon(Icons.playlist_add),
            tooltip: Strings.blacklistImportPreset,
            onPressed: _importPreset,
          ),
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: Strings.add,
            onPressed: _showAddDialog,
          ),
        ],
      ),
      body: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '每行是一条规则，普通条件须同时满足，~条件组至少满足一个，换行表示任选一条规则。\n支持：标签、-排除标签、~任选标签、*通配符；rating、type、id、score、width、height、favcount、tagcount。数值可用 >=100 或 10..20。',
            ),
            const SizedBox(height: 16),
            if (issues.isNotEmpty) ...[
              Text(
                '存在无法识别的旧规则。以下规则当前不会生效，其他有效规则仍会正常屏蔽；请修正或删除后按支持的语法重新添加：\n${issues.map((issue) => '${issue.rule}：${issue.message}').join('\n')}',
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
              const SizedBox(height: 16),
            ],
            if (tags.isEmpty) const Text(Strings.blacklistEmpty),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: tags.map((tag) {
                return Chip(
                  label: Text(tag),
                  side: validateBlacklistRule(tag) == null
                      ? null
                      : BorderSide(color: Theme.of(context).colorScheme.error),
                  onDeleted: () => ref
                      .read(settingsProvider.notifier)
                      .removeBlacklistTag(tag),
                  deleteIcon: const Icon(Icons.close, size: 18),
                );
              }).toList(),
            ),
          ],
        ),
      ),
    );
  }
}
