import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/blacklist/blacklist_rules.dart';
import 'settings_provider.dart';

final blacklistMatcherProvider = Provider<BlacklistMatcher>((ref) {
  final (enabled, rules) = ref.watch(
    settingsProvider.select(
      (settings) => (settings.enableBlacklist, settings.blacklistedTags),
    ),
  );
  return BlacklistMatcher.fromRules(rules, enabled: enabled);
});
