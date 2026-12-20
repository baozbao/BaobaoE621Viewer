import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_e621_viewer/core/blacklist/blacklist_rules.dart';
import 'package:flutter_e621_viewer/features/posts/models/e621_post.dart';
import 'package:flutter_e621_viewer/features/settings/providers/blacklist_provider.dart';
import 'package:flutter_e621_viewer/features/settings/providers/settings_provider.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_e621_viewer/core/constants/pref_keys.dart';

E621Post post({
  List<String> tags = const [],
  String rating = 's',
  int score = 100,
  int id = 42,
  String type = 'jpg',
}) => E621Post(
  id: id,
  createdAt: '2026-01-01',
  file: PostFile(width: 100, height: 200, ext: type, size: 1000, md5: 'test'),
  preview: const PostPreview(width: 100, height: 200),
  score: PostScore(up: score, down: 0, total: score),
  tags: PostTags(general: tags),
  rating: rating,
  favCount: 5,
  flags: const PostFlags(pending: false, flagged: false, deleted: false),
);

void main() {
  test('colon tags stay literal, including existing saved rules', () {
    for (final tag in ['16:9', '1:1', 're:zero', ':3']) {
      expect(validateBlacklistRule(tag), isNull, reason: tag);
      final matcher = BlacklistMatcher.fromRules([tag]);
      expect(matcher.issues, isEmpty, reason: tag);
      expect(matcher.isBlocked(post(tags: [tag])), isTrue, reason: tag);
      expect(
        matcher.isBlocked(post(tags: ['unrelated'])),
        isFalse,
        reason: tag,
      );
      expect(
        BlacklistMatcher.fromRules(['-$tag']).isBlocked(post(tags: [tag])),
        isFalse,
        reason: tag,
      );
    }
  });

  test(
    'one line AND, separate lines OR; negative rating preserves safe matches',
    () {
      final matcher = BlacklistMatcher.fromRules(['young -rating:s', 'gore']);
      expect(matcher.isBlocked(post(tags: ['young'], rating: 's')), isFalse);
      expect(matcher.isBlocked(post(tags: ['young'], rating: 'q')), isTrue);
      expect(matcher.isBlocked(post(tags: ['young'], rating: 'e')), isTrue);
      expect(matcher.isBlocked(post(tags: ['gore'], rating: 's')), isTrue);
      expect(matcher.isBlocked(post(tags: [], rating: 'e')), isFalse);
    },
  );

  test('negative tags, optional OR group, wildcard and combined prefixes', () {
    final matcher = BlacklistMatcher.fromRules([
      'animal -clothed ~red_* ~blue',
    ]);
    expect(matcher.isBlocked(post(tags: ['animal', 'red_fur'])), isTrue);
    expect(matcher.isBlocked(post(tags: ['animal', 'blue'])), isTrue);
    expect(matcher.isBlocked(post(tags: ['animal', 'green'])), isFalse);
    expect(
      matcher.isBlocked(post(tags: ['animal', 'red_fur', 'clothed'])),
      isFalse,
    );
    expect(
      BlacklistMatcher.fromRules(['~-clothed ~blue']).isBlocked(post()),
      isTrue,
    );
    expect(
      BlacklistMatcher.fromRules([
        'red_*',
      ]).isBlocked(post(tags: ['infrared_fur'])),
      isFalse,
    );
    expect(
      BlacklistMatcher.fromRules([
        'cat_(*)',
      ]).isBlocked(post(tags: ['cat_(test)'])),
      isTrue,
    );
  });

  test('rating aliases, type, numeric comparison and inclusive range', () {
    final matcher = BlacklistMatcher.fromRules([
      'rating:safe type:jpg id:40..45 score:>=100',
    ]);
    expect(matcher.isBlocked(post()), isTrue);
    expect(matcher.isBlocked(post(score: 99)), isFalse);
    expect(matcher.isBlocked(post(id: 46)), isFalse);
    expect(matcher.isBlocked(post(type: 'png')), isFalse);
    expect(
      BlacklistMatcher.fromRules(['score:..100']).isBlocked(post()),
      isTrue,
    );
    expect(
      BlacklistMatcher.fromRules(['score:100..']).isBlocked(post()),
      isTrue,
    );
    expect(
      BlacklistMatcher.fromRules(['-rating:explicit']).isBlocked(post()),
      isTrue,
    );
    expect(
      BlacklistMatcher.fromRules(['score:<0']).isBlocked(post(score: -1)),
      isTrue,
    );
  });

  test('all tag groups participate and comments do not become rules', () {
    final artistPost = post().copyWith(
      tags: const PostTags(artist: ['artist_name'], meta: ['animated']),
    );
    expect(
      BlacklistMatcher.fromRules(['artist_*']).isBlocked(artistPost),
      isTrue,
    );
    expect(
      BlacklistMatcher.fromRules(['# a comment', ' \t ']).isBlocked(artistPost),
      isFalse,
    );
    expect(
      BlacklistMatcher.fromRules([' ANIMATED # note ']).isBlocked(artistPost),
      isTrue,
    );
  });

  test(
    'unsupported syntax is reported and invalid rules do not block unrelated posts',
    () {
      for (final rule in [
        'pool:123',
        'rating:unknown',
        'score:wat',
        'id:8..2',
        'foo,bar',
        'foo | bar',
        '-',
      ]) {
        expect(validateBlacklistRule(rule), isNotNull, reason: rule);
        final matcher = BlacklistMatcher.fromRules([rule]);
        expect(matcher.issues, isNotEmpty, reason: rule);
        expect(matcher.isBlocked(post()), isFalse, reason: rule);
      }
      final mixed = BlacklistMatcher.fromRules(['gore', 'pool:123']);
      expect(mixed.issues, isNotEmpty);
      expect(mixed.isBlocked(post(tags: ['gore'])), isTrue);
      expect(mixed.isBlocked(post(tags: ['other'])), isFalse);
      expect(
        BlacklistMatcher.fromRules([
          'pool:123',
        ], enabled: false).isBlocked(post()),
        isFalse,
      );
      expect(
        BlacklistMatcher.fromRules([
          'rating:s',
        ], enabled: false).isBlocked(post()),
        isFalse,
      );
    },
  );

  test('only valid plain tags are eligible for server query exclusions', () {
    final matcher = BlacklistMatcher.fromRules([
      'gore',
      '16:9',
      'young -rating:s',
      '~red ~blue',
      '-foo',
      'score:>=100',
      'pool:123',
    ]);
    expect(matcher.serverExcludedTags, ['gore', '16:9']);
  });

  test(
    'settings preserve compound lines and old single-tag preferences',
    () async {
      SharedPreferences.setMockInitialValues({
        PrefKeys.blacklistedTags: ['gore', '16:9'],
      });
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [sharedPreferencesProvider.overrideWithValue(prefs)],
      );
      addTearDown(container.dispose);
      final notifier = container.read(settingsProvider.notifier);
      expect(
        notifier.addBlacklistTags(['young -rating:s\n~red ~blue']),
        isNull,
      );
      expect(container.read(settingsProvider).blacklistedTags, [
        'gore',
        '16:9',
        'young -rating:s',
        '~red ~blue',
      ]);
      expect(prefs.getStringList(PrefKeys.blacklistedTags), [
        'gore',
        '16:9',
        'young -rating:s',
        '~red ~blue',
      ]);
      expect(notifier.addBlacklistTags(['new_tag', 'pool:123']), isNotNull);
      expect(
        container.read(settingsProvider).blacklistedTags,
        isNot(contains('new_tag')),
      );
      expect(
        container
            .read(blacklistMatcherProvider)
            .isBlocked(post(tags: ['gore'])),
        isTrue,
      );
      expect(container.read(blacklistMatcherProvider).issues, isEmpty);
      expect(
        container
            .read(blacklistMatcherProvider)
            .isBlocked(post(tags: ['unrelated'])),
        isFalse,
      );
      notifier.updateEnableBlacklist(false);
      expect(
        container
            .read(blacklistMatcherProvider)
            .isBlocked(post(tags: ['gore'])),
        isFalse,
      );
    },
  );
}
