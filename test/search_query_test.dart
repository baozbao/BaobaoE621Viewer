import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_e621_viewer/features/search/models/search_query.dart';

void main() {
  test(
    'plain tags keep current controls; complete history clears absent ones',
    () {
      final plain = SearchQuery.parse(
        'cat score:>=100',
        currentSort: 'order:id',
        currentRatings: {RatingFilter.safe},
        currentMediaTypes: {MediaType.video},
        parseMediaTypes: true,
      );
      expect(plain.sort, 'order:id');
      expect(plain.ratings, {RatingFilter.safe});
      expect(plain.mediaTypes, {MediaType.video});

      final history = SearchQuery.parse(
        'cat order:score',
        currentSort: plain.sort,
        currentRatings: plain.ratings,
        currentMediaTypes: plain.mediaTypes,
        parseMediaTypes: true,
      );
      expect(history.serialize(), 'cat order:score');
      expect(history.ratings, isEmpty);
      expect(history.mediaTypes, isEmpty);
    },
  );

  test('all rating selections round trip into the same executable query', () {
    for (var mask = 0; mask < 8; mask++) {
      final selected = {
        for (var i = 0; i < RatingFilter.values.length; i++)
          if ((mask & (1 << i)) != 0) RatingFilter.values[i],
      };
      final original = SearchQuery(tags: 'cat', ratings: selected).serialize();
      final restored = SearchQuery.parse(
        original,
        currentRatings: {RatingFilter.explicit},
      );
      expect(restored.serialize(), original, reason: 'rating mask $mask');
    }
    expect(
      const SearchQuery(
        ratings: {RatingFilter.safe, RatingFilter.explicit},
      ).serialize(),
      'order:score -rating:q',
    );
  });

  test(
    'old history with positive multi-rating tokens restores union intent',
    () {
      final query = SearchQuery.parse('cat order:id rating:s rating:q');
      expect(query.ratings, {RatingFilter.safe, RatingFilter.questionable});
      expect(query.serialize(), 'cat order:id -rating:e');
    },
  );

  test('contradictory explicit ratings stay in the raw query', () {
    final query = SearchQuery.parse('cat order:id rating:s -rating:s');
    expect(query.tags, 'cat rating:s -rating:s');
    expect(query.ratings, isEmpty);
    expect(query.serialize(), contains('rating:s -rating:s'));
  });

  test('download media filters round trip without broken parentheses', () {
    for (final selected in [
      <MediaType>{},
      {MediaType.image},
      {MediaType.video},
      {MediaType.image, MediaType.video},
    ]) {
      final original = SearchQuery(
        tags: 'cat ( ~species:a ~species:b )',
        mediaTypes: selected,
      ).serialize();
      final restored = SearchQuery.parse(original, parseMediaTypes: true);
      expect(restored.serialize(), original);
      expect(restored.tags, 'cat ( ~species:a ~species:b )');
    }
    final reversed = SearchQuery.parse(
      'cat order:id (~type:mp4 ~type:webm)',
      parseMediaTypes: true,
    );
    expect(reversed.mediaTypes, {MediaType.video});
  });

  test('browse keeps download history media expressions and unknown groups', () {
    for (final media in ['( ~type:webm ~type:mp4 )', '-type:webm -type:mp4']) {
      final query = SearchQuery.parse(
        'cat $media ( ~artist:a ( ~artist:b ~artist:c ) ) order:id -rating:e',
      );
      expect(query.tags, contains(media));
      expect(query.tags, contains('( ~artist:a ( ~artist:b ~artist:c ) )'));
      expect(query.ratings, {RatingFilter.safe, RatingFilter.questionable});
      expect(
        SearchQuery.parse(query.serialize(), parseMediaTypes: true).serialize(),
        SearchQuery.parse(
          'cat $media ( ~artist:a ( ~artist:b ~artist:c ) ) order:id -rating:e',
          parseMediaTypes: true,
        ).serialize(),
      );
    }
  });

  test(
    'specific unsupported media expressions are preserved without widening',
    () {
      final query = SearchQuery.parse(
        'cat type:gif -type:webm order:id',
        currentMediaTypes: {MediaType.video},
        parseMediaTypes: true,
      );
      expect(query.mediaTypes, isEmpty);
      expect(
        tokenizeSearchQuery(query.serialize()),
        containsAll(['type:gif', '-type:webm']),
      );
    },
  );

  test('tokenization keeps grouping boundaries and quoted text intact', () {
    expect(
      tokenizeSearchQuery(' cat  ( ~dog ( ~bird ~fish ) ) source:"a b" '),
      ['cat', '( ~dog ( ~bird ~fish ) )', 'source:"a b"'],
    );
    expect(
      const SearchQuery(tags: '( ~a ~b ) ( ~c ~d ) cat cat').serialize(),
      '( ~a ~b ) ( ~c ~d ) cat order:score',
    );
  });
}
