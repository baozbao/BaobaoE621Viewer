/// Controls shared by the browse and download queries.
enum RatingFilter { safe, questionable, explicit }

extension RatingFilterX on RatingFilter {
  String get tag => switch (this) {
    RatingFilter.safe => 'rating:s',
    RatingFilter.questionable => 'rating:q',
    RatingFilter.explicit => 'rating:e',
  };
}

enum MediaType { image, video }

List<String> ratingFilterTags(Set<RatingFilter> selected) {
  if (selected.isEmpty || selected.length == RatingFilter.values.length) {
    return const [];
  }
  if (selected.length == 1) return [selected.single.tag];
  return [
    for (final rating in RatingFilter.values)
      if (!selected.contains(rating)) '-${rating.tag}',
  ];
}

/// GIF remains an image; the two supported video extensions form one OR group.
List<String> mediaTypeFilterTags(Set<MediaType> selected) {
  if (selected.length != 1) return const [];
  return selected.single == MediaType.image
      ? ['-type:webm', '-type:mp4']
      : ['( ~type:webm ~type:mp4 )'];
}

/// Split only at top level, so an OR group survives parsing and deduplication.
/// Unknown metatags and nested groups belong to the user's raw query.
List<String> tokenizeSearchQuery(String query) {
  final tokens = <String>[];
  var start = -1;
  var depth = 0;
  var quoted = false;
  var escaped = false;
  for (var i = 0; i < query.length; i++) {
    final char = query[i];
    if (start == -1) {
      if (char.trim().isEmpty) continue;
      start = i;
    }
    if (escaped) {
      escaped = false;
      continue;
    }
    if (char == '\\') {
      escaped = true;
      continue;
    }
    if (char == '"') quoted = !quoted;
    if (!quoted) {
      if (char == '(') depth++;
      if (char == ')' && depth > 0) depth--;
      if (char.trim().isEmpty && depth == 0) {
        tokens.add(query.substring(start, i));
        start = -1;
      }
    }
  }
  if (start != -1) tokens.add(query.substring(start));
  return tokens;
}

class SearchQuery {
  const SearchQuery({
    this.tags = '',
    this.sort = 'order:score',
    this.ratings = const {},
    this.mediaTypes = const {},
  });

  final String tags;
  final String sort;
  final Set<RatingFilter> ratings;
  final Set<MediaType> mediaTypes;

  /// Generated history always includes order:, making it a complete snapshot.
  /// A plain tag edit keeps the controls; a complete query resets absent ones.
  /// Browse has no media control, so it leaves all media expressions in [tags].
  factory SearchQuery.parse(
    String text, {
    String currentSort = 'order:score',
    Set<RatingFilter> currentRatings = const {},
    Set<MediaType> currentMediaTypes = const {},
    bool parseMediaTypes = false,
  }) {
    final tokens = tokenizeSearchQuery(text);
    final orders = tokens.where(
      (token) => token.toLowerCase().startsWith('order:') && token.length > 6,
    );
    final complete = orders.isNotEmpty;
    final raw = <String>[];
    final ratingTokens = <String>[];
    final included = <RatingFilter>{};
    final excluded = <RatingFilter>{};
    final mediaTokens = <String>[];
    var videoGroup = false;
    var hasUnknownMedia = false;

    for (final token in tokens) {
      final lower = token.toLowerCase();
      if (orders.contains(token)) continue;
      final ratingMatch = RegExp(
        r'^(-?)rating:(s|safe|q|questionable|e|explicit)$',
      ).firstMatch(lower);
      if (ratingMatch != null) {
        final rating = switch (ratingMatch[2]) {
          's' || 'safe' => RatingFilter.safe,
          'q' || 'questionable' => RatingFilter.questionable,
          _ => RatingFilter.explicit,
        };
        (ratingMatch[1]!.isEmpty ? included : excluded).add(rating);
        ratingTokens.add(token);
        continue;
      }
      if (parseMediaTypes) {
        if (lower == '-type:webm' || lower == '-type:mp4') {
          mediaTokens.add(token);
          continue;
        }
        if (_isVideoGroup(lower)) {
          videoGroup = true;
          mediaTokens.add(token);
          continue;
        }
        if (RegExp(r'(^|[\s(])[-~]?type:').hasMatch(lower)) {
          hasUnknownMedia = true;
        }
      }
      raw.add(token);
    }

    var ratings = complete ? <RatingFilter>{} : {...currentRatings};
    if (ratingTokens.isNotEmpty) {
      ratings = included.isEmpty ? RatingFilter.values.toSet() : included;
      ratings = ratings.difference(excluded);
      // An impossible manual query must stay impossible, rather than turning
      // an empty intersection into the UI's "all ratings" sentinel.
      if (ratings.isEmpty) raw.addAll(ratingTokens);
    }

    var mediaTypes = complete ? <MediaType>{} : {...currentMediaTypes};
    if (parseMediaTypes && (mediaTokens.isNotEmpty || hasUnknownMedia)) {
      final media = mediaTokens.map((token) => token.toLowerCase()).toSet();
      if (videoGroup && media.length == 1) {
        mediaTypes = {MediaType.video};
      } else if (!videoGroup &&
          media.contains('-type:webm') &&
          media.contains('-type:mp4')) {
        mediaTypes = {MediaType.image};
      } else {
        // A single extension or unsupported expression is more specific than
        // the image/video control, so preserve it without broadening it.
        mediaTypes = {};
        raw.addAll(mediaTokens);
      }
    }
    return SearchQuery(
      tags: raw.join(' '),
      sort: orders.isEmpty ? currentSort : orders.last.toLowerCase(),
      ratings: ratings,
      mediaTypes: mediaTypes,
    );
  }

  String serialize() {
    final seen = <String>{};
    return [
      ...tokenizeSearchQuery(tags),
      if (sort.trim().isNotEmpty) sort.trim(),
      ...ratingFilterTags(ratings),
      ...mediaTypeFilterTags(mediaTypes),
    ].where((token) => token.isNotEmpty && seen.add(token)).join(' ');
  }

  static bool _isVideoGroup(String token) {
    if (!token.startsWith('(') || !token.endsWith(')')) return false;
    final inner = token
        .substring(1, token.length - 1)
        .trim()
        .split(RegExp(r'\s+'));
    return inner.length == 2 &&
        inner.toSet().containsAll({'~type:webm', '~type:mp4'});
  }
}
