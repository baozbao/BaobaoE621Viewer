import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_e621_viewer/core/constants/pref_keys.dart';
import 'package:flutter_e621_viewer/features/home/widgets/search_bar_widget.dart';
import 'package:flutter_e621_viewer/features/posts/models/e621_post.dart';
import 'package:flutter_e621_viewer/features/posts/providers/post_list_provider.dart';
import 'package:flutter_e621_viewer/features/posts/repositories/post_repository.dart';
import 'package:flutter_e621_viewer/features/settings/providers/settings_provider.dart';

class _RecordingPostRepository extends PostRepository {
  _RecordingPostRepository(super.dio);

  final queries = <String>[];

  @override
  Future<List<E621Post>> getPosts({
    required String tags,
    int page = 1,
    int limit = 75,
    CancelToken? cancelToken,
  }) async {
    queries.add(tags);
    return [];
  }

  @override
  Future<int> fetchTotalPostCount({
    required String tags,
    CancelToken? cancelToken,
  }) async => 0;
}

void main() {
  for (final history in ['cat order:id rating:s', 'dog order:id']) {
    testWidgets('点击历史恢复完整条件并发送正确请求：$history', (tester) async {
      SharedPreferences.setMockInitialValues({
        PrefKeys.searchHistory: [history],
      });
      final prefs = await SharedPreferences.getInstance();
      final dio = Dio();
      final repository = _RecordingPostRepository(dio);
      final container = ProviderContainer(
        overrides: [
          sharedPreferencesProvider.overrideWithValue(prefs),
          postRepositoryProvider.overrideWithValue(repository),
        ],
      );
      addTearDown(() {
        container.dispose();
        dio.close(force: true);
      });
      final notifier = container.read(postListProvider.notifier);
      notifier.setSort('order:favcount');
      notifier.toggleRating(RatingFilter.explicit);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SearchBarWidget<PostListState>(
                stateProvider: postListProvider,
                displayTagsOf: (state) => state.displayTags,
                onSearch: (ref, query) =>
                    ref.read(postListProvider.notifier).search(query),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(SearchBar));
      await tester.pumpAndSettle();
      await tester.tap(find.text(history));
      await tester.pumpAndSettle();

      final state = container.read(postListProvider);
      expect(state.currentSort, 'order:id');
      expect(
        state.ratingFilters,
        history.contains('rating:s') ? {RatingFilter.safe} : isEmpty,
      );
      expect(repository.queries.last, history);
      expect(tester.takeException(), isNull);
    });
  }
}
