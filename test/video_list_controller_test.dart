import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_demo/config/subscriptions_config.dart';
import 'package:flutter_rust_demo/controller/subscriptions_controller.dart';
import 'package:flutter_rust_demo/controller/video_list_controller.dart';
import 'package:flutter_rust_demo/service/youtube_service.dart';
import 'package:flutter_rust_demo/src/rust/api/youtube.dart';
import 'package:flutter_rust_demo/src/rust/frb_generated.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingRustLibApi implements RustLibApi {
  int feedUrlForChannelCalls = 0;
  int fetchVideosCalls = 0;
  int mergeAndFilterCalls = 0;
  List<String>? lastFeedUrls;

  List<Video> fetchVideosResult = const [];

  @override
  Future<String> crateApiYoutubeFeedUrlForChannel({
    required String channelId,
    required bool longOnly,
  }) async {
    feedUrlForChannelCalls++;
    throw StateError('feedUrlForChannel FFI should not be called');
  }

  @override
  Future<String> crateApiYoutubeFeedUrlForPlaylist({
    required String playlistId,
  }) async {
    throw StateError('feedUrlForPlaylist FFI should not be called');
  }

  @override
  Future<List<Video>> crateApiYoutubeFetchVideos({
    required List<String> feedUrls,
    required String keyword,
  }) async {
    fetchVideosCalls++;
    lastFeedUrls = feedUrls;
    return fetchVideosResult;
  }

  @override
  Future<List<Video>> crateApiYoutubeMergeAndFilter({
    required List<Video> videos,
    required String keyword,
  }) async {
    mergeAndFilterCalls++;
    throw StateError('mergeAndFilter FFI should not be called');
  }

  @override
  Future<List<Video>> crateApiYoutubeParseFeed({required String xml}) async {
    throw UnimplementedError();
  }

  @override
  Future<List<ChannelCandidate>> crateApiYoutubeSearchChannels({
    required String query,
  }) async {
    throw UnimplementedError();
  }
}

List<Video> _sampleVideos() => const [
  Video(
    videoId: 'v3',
    title: 'Azure AI Foundry',
    channelId: 'UCFtEEv80fQVKkD4h1PF-Xqw',
    channelName: 'Microsoft',
    published: '2026-12-18T10:00:00+00:00',
    thumbnailUrl: 'https://i.ytimg.com/vi/v3/hqdefault.jpg',
    description: 'Cloud engineering overview',
    viewCount: 500,
    likeCount: 50,
    url: 'https://www.youtube.com/watch?v=v3',
  ),
  Video(
    videoId: 'v2',
    title: '黑洞與時間膨脹',
    channelId: 'UCuHHKbwC0TWjeqxbqdO-N_g',
    channelName: 'PanSci 泛科學',
    published: '2026-12-17T10:00:00+00:00',
    thumbnailUrl: 'https://i.ytimg.com/vi/v2/hqdefault.jpg',
    description: '相對論與宇宙學入門',
    viewCount: 1200,
    likeCount: 120,
    url: 'https://www.youtube.com/watch?v=v2',
  ),
  Video(
    videoId: 'v1',
    title: 'Dart Performance Tips',
    channelId: 'UC0000000000000000000001',
    channelName: 'Flutter Dev',
    published: '2026-12-16T10:00:00+00:00',
    thumbnailUrl: 'https://i.ytimg.com/vi/v1/hqdefault.jpg',
    description: 'Avoiding unnecessary FFI serialization',
    viewCount: 300,
    likeCount: 30,
    url: 'https://www.youtube.com/watch?v=v1',
  ),
];


class _FetchCall {
  const _FetchCall({required this.channelIds, required this.longOnly});

  final List<String> channelIds;
  final bool longOnly;
}

class _FakeYoutubeService extends YoutubeService {
  _FakeYoutubeService({
    required this.videosByChannel,
    this.longOnlyVideosByChannel,
  });

  final Map<String, List<Video>> videosByChannel;
  final Map<String, List<Video>>? longOnlyVideosByChannel;
  final List<_FetchCall> fetchCalls = [];
  final Set<String> failingChannelIds = {};
  int filterCallCount = 0;

  int get totalChannelRequests =>
      fetchCalls.fold(0, (sum, call) => sum + call.channelIds.length);

  void resetMetrics() {
    fetchCalls.clear();
    filterCallCount = 0;
  }

  @override
  Future<List<Video>> fetchChannelVideos({
    required List<String> channelIds,
    required bool longOnly,
  }) async {
    fetchCalls.add(
      _FetchCall(channelIds: List<String>.from(channelIds), longOnly: longOnly),
    );
    for (final id in channelIds) {
      if (failingChannelIds.contains(id)) {
        throw YoutubeServiceException('Simulated failure for $id');
      }
    }
    final source =
        longOnly && longOnlyVideosByChannel != null
            ? longOnlyVideosByChannel!
            : videosByChannel;
    return [for (final id in channelIds) ...?source[id]];
  }

  @override
  List<Video> filterVideos(List<Video> videos, String keyword) {
    filterCallCount++;
    final seen = <String>{};
    final needle = keyword.trim().toLowerCase();
    final filtered = <Video>[];
    for (final video in videos) {
      if (!seen.add(video.videoId)) continue;
      if (needle.isNotEmpty) {
        final inTitle = video.title.toLowerCase().contains(needle);
        final inChannel = video.channelName.toLowerCase().contains(needle);
        final inDesc = video.description.toLowerCase().contains(needle);
        if (!inTitle && !inChannel && !inDesc) continue;
      }
      filtered.add(video);
    }
    filtered.sort((a, b) => b.published.compareTo(a.published));
    return filtered;
  }
}

Video _makeVideo({
  required String id,
  required String channelId,
  required String title,
  required String published,
  String channelName = 'Channel',
  String description = '',
}) {
  return Video(
    videoId: id,
    title: title,
    channelId: channelId,
    channelName: channelName,
    published: published,
    thumbnailUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
    description: description,
    url: 'https://www.youtube.com/watch?v=$id',
  );
}


void _dartFilterTests() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('VideoListController', () {
    late _RecordingRustLibApi mockApi;
    late ProviderContainer container;

    setUp(() {
      mockApi = _RecordingRustLibApi()..fetchVideosResult = _sampleVideos();
      RustLib.initMock(api: mockApi);
      SharedPreferences.setMockInitialValues({
        'user_channels_v2': jsonEncode([
          {'name': 'Chan 1', 'channelId': 'UC0000000000000000000001'},
          {'name': 'Chan 2', 'channelId': 'UC0000000000000000000002'},
          {'name': 'Chan 3', 'channelId': 'UC0000000000000000000003'},
          {'name': 'Chan 4', 'channelId': 'UC0000000000000000000004'},
          {'name': 'Chan 5', 'channelId': 'UC0000000000000000000005'},
        ]),
        'long_only': false,
      });
      container = ProviderContainer();
    });

    tearDown(() {
      container.dispose();
      RustLib.dispose();
    });

    test(
      'build executes 1 FFI call for 7 channels and zero mergeAndFilter calls',
      () async {
        final videos = await container.read(videoListProvider.future);

        expect(videos.map((v) => v.videoId), ['v2', 'v1', 'v3']);
        expect(mockApi.feedUrlForChannelCalls, 0);
        expect(mockApi.fetchVideosCalls, 1);
        expect(mockApi.mergeAndFilterCalls, 0);
        expect(mockApi.lastFeedUrls, hasLength(7));
      },
    );

    test(
      'setKeyword filters in Dart with zero FFI calls and returns cached videos when cleared',
      () async {
        final initial = await container.read(videoListProvider.future);
        final notifier = container.read(videoListProvider.notifier);

        notifier.setKeyword('泛科學');
        expect(
          container.read(videoListProvider).value?.map((v) => v.videoId),
          ['v2'],
        );

        notifier.setKeyword('ffi');
        expect(
          container.read(videoListProvider).value?.map((v) => v.videoId),
          ['v1'],
        );

        notifier.setKeyword('   ');
        final cleared = container.read(videoListProvider).value;
        expect(cleared?.map((v) => v.videoId), initial.map((v) => v.videoId));
        expect(notifier.keyword, '');

        notifier.setKeyword('');
        final empty = container.read(videoListProvider).value;
        expect(empty?.map((v) => v.videoId), initial.map((v) => v.videoId));

        expect(mockApi.feedUrlForChannelCalls, 0);
        expect(mockApi.fetchVideosCalls, 1);
        expect(mockApi.mergeAndFilterCalls, 0);
      },
    );

    test(
      'refresh keeps active keyword filter in Dart with 1 fetchVideos FFI call',
      () async {
        await container.read(videoListProvider.future);
        final notifier = container.read(videoListProvider.notifier);

        notifier.setKeyword('AZURE');
        expect(
          container.read(videoListProvider).value?.map((v) => v.videoId),
          ['v3'],
        );

        await notifier.refresh();
        expect(
          container.read(videoListProvider).value?.map((v) => v.videoId),
          ['v3'],
        );
        expect(mockApi.feedUrlForChannelCalls, 0);
        expect(mockApi.fetchVideosCalls, 2);
        expect(mockApi.mergeAndFilterCalls, 0);
      },
    );
  });
}

void _cacheTests() {
  // 2 seed channels + 4 pre-existing user channels = 6 initial channels;
  // adding 1 more user channel reaches the 7-channel max.
  final seed1 = seedChannels[0].channelId;
  final seed2 = seedChannels[1].channelId;
  const user1 = 'UC1111111111111111111111';
  const user2 = 'UC2222222222222222222222';
  const user3 = 'UC3333333333333333333333';
  const user4 = 'UC4444444444444444444444';
  const user5 = 'UC5555555555555555555555';

  Map<String, List<Video>> buildFixtureVideos() => {
    seed1: [
      _makeVideo(
        id: 'v_seed1',
        channelId: seed1,
        channelName: 'PanSci',
        title: 'Science Rust Video',
        published: '2026-12-10T10:00:00+00:00',
      ),
    ],
    seed2: [
      _makeVideo(
        id: 'v_seed2',
        channelId: seed2,
        channelName: 'Microsoft',
        title: 'Cloud Keynote',
        published: '2026-12-11T10:00:00+00:00',
      ),
    ],
    user1: [
      _makeVideo(
        id: 'v_user1',
        channelId: user1,
        channelName: 'User 1',
        title: 'Flutter Tips',
        published: '2026-12-12T10:00:00+00:00',
      ),
    ],
    user2: [
      _makeVideo(
        id: 'v_user2',
        channelId: user2,
        channelName: 'User 2',
        title: 'Dart Async Deep Dive',
        published: '2026-12-13T10:00:00+00:00',
      ),
    ],
    user3: [
      _makeVideo(
        id: 'v_user3',
        channelId: user3,
        channelName: 'User 3',
        title: 'Rust FFI Guide',
        published: '2026-12-14T10:00:00+00:00',
      ),
    ],
    user4: [
      _makeVideo(
        id: 'v_user4',
        channelId: user4,
        channelName: 'User 4',
        title: 'Riverpod Architecture',
        published: '2026-12-15T10:00:00+00:00',
      ),
    ],
    user5: [
      _makeVideo(
        id: 'v_user5',
        channelId: user5,
        channelName: 'User 5',
        title: 'Rust Performance Tricks',
        published: '2026-12-16T10:00:00+00:00',
      ),
    ],
  };

  void setSixInitialChannels({bool longOnly = false}) {
    SharedPreferences.setMockInitialValues({
      'user_channels_v2': jsonEncode([
        {'name': 'User 1', 'channelId': user1},
        {'name': 'User 2', 'channelId': user2},
        {'name': 'User 3', 'channelId': user3},
        {'name': 'User 4', 'channelId': user4},
      ]),
      'long_only': longOnly,
    });
  }

  ProviderContainer createContainer(_FakeYoutubeService service) {
    final container = ProviderContainer(
      retry: (_, _) => null,
      overrides: [youtubeServiceProvider.overrideWithValue(service)],
    );
    addTearDown(container.dispose);
    return container;
  }

  group('VideoListController incremental per-channel cache', () {
    test(
      'adding 1 channel to 6 cached channels fetches only the 1 new channel (1 request vs 7)',
      () async {
        setSixInitialChannels();
        final fakeService = _FakeYoutubeService(
          videosByChannel: buildFixtureVideos(),
        );
        final container = createContainer(fakeService);

        final initial = await container.read(videoListProvider.future);
        expect(initial.map((v) => v.channelId).toSet(), {
          seed1,
          seed2,
          user1,
          user2,
          user3,
          user4,
        });
        expect(fakeService.fetchCalls, hasLength(1));
        expect(fakeService.totalChannelRequests, 6);

        // Add the 7th channel: previously issued 7 channel requests; now only 1.
        fakeService.resetMetrics();
        final err = await container
            .read(subscriptionsProvider.notifier)
            .addChannelById(user5, name: 'User 5');
        expect(err, isNull);

        final afterAdd = await container.read(videoListProvider.future);
        expect(fakeService.fetchCalls, hasLength(1));
        expect(fakeService.fetchCalls.single.channelIds, [user5]);
        expect(fakeService.fetchCalls.single.longOnly, isFalse);
        expect(fakeService.totalChannelRequests, 1);

        // Merged & sorted descending by published timestamp.
        expect(afterAdd.map((v) => v.videoId).toList(), [
          'v_user5',
          'v_user4',
          'v_user3',
          'v_user2',
          'v_user1',
          'v_seed2',
          'v_seed1',
        ]);
      },
    );

    test(
      'removing 1 channel from 7 cached channels makes 0 fetch calls (0 requests vs 6) and removes its videos',
      () async {
        setSixInitialChannels();
        final fakeService = _FakeYoutubeService(
          videosByChannel: buildFixtureVideos(),
        );
        final container = createContainer(fakeService);

        await container.read(videoListProvider.future);
        await container
            .read(subscriptionsProvider.notifier)
            .addChannelById(user5, name: 'User 5');
        final sevenChannelVideos = await container.read(
          videoListProvider.future,
        );
        expect(sevenChannelVideos, hasLength(7));

        // Remove 1 channel from 7: previously issued 6 channel requests; now 0.
        fakeService.resetMetrics();
        await container
            .read(subscriptionsProvider.notifier)
            .removeChannel(user3);

        final afterRemove = await container.read(videoListProvider.future);
        expect(fakeService.fetchCalls, isEmpty);
        expect(fakeService.totalChannelRequests, 0);
        expect(afterRemove.any((v) => v.channelId == user3), isFalse);
        expect(afterRemove.map((v) => v.videoId).toList(), [
          'v_user5',
          'v_user4',
          'v_user2',
          'v_user1',
          'v_seed2',
          'v_seed1',
        ]);
      },
    );

    test(
      'toggling longOnly clears cache and fetches all active channels in one batch',
      () async {
        setSixInitialChannels(longOnly: false);
        final longOnlyFixtures = {
          for (final entry in buildFixtureVideos().entries)
            entry.key: [
              _makeVideo(
                id: '${entry.value.first.videoId}_long',
                channelId: entry.key,
                title: '${entry.value.first.title} (Long)',
                published: entry.value.first.published,
              ),
            ],
        };
        final fakeService = _FakeYoutubeService(
          videosByChannel: buildFixtureVideos(),
          longOnlyVideosByChannel: longOnlyFixtures,
        );
        final container = createContainer(fakeService);

        await container.read(videoListProvider.future);
        fakeService.resetMetrics();

        await container.read(longOnlyProvider.notifier).setLongOnly(true);
        final afterToggle = await container.read(videoListProvider.future);

        expect(fakeService.fetchCalls, hasLength(1));
        expect(fakeService.fetchCalls.single.longOnly, isTrue);
        expect(fakeService.fetchCalls.single.channelIds, [
          seed1,
          seed2,
          user1,
          user2,
          user3,
          user4,
        ]);
        expect(fakeService.totalChannelRequests, 6);
        expect(afterToggle.every((v) => v.videoId.endsWith('_long')), isTrue);
      },
    );

    test(
      'refresh() clears cache and fetches all active channels in one batch',
      () async {
        setSixInitialChannels();
        final fakeService = _FakeYoutubeService(
          videosByChannel: buildFixtureVideos(),
        );
        final container = createContainer(fakeService);

        await container.read(videoListProvider.future);
        fakeService.resetMetrics();

        await container.read(videoListProvider.notifier).refresh();
        final afterRefresh = await container.read(videoListProvider.future);

        expect(fakeService.fetchCalls, hasLength(1));
        expect(fakeService.fetchCalls.single.channelIds, [
          seed1,
          seed2,
          user1,
          user2,
          user3,
          user4,
        ]);
        expect(fakeService.totalChannelRequests, 6);
        expect(afterRefresh, hasLength(6));
      },
    );

    test(
      'setKeyword filters cached videos with 0 fetch calls and persists across subscription edits',
      () async {
        setSixInitialChannels();
        final fakeService = _FakeYoutubeService(
          videosByChannel: buildFixtureVideos(),
        );
        final container = createContainer(fakeService);

        await container.read(videoListProvider.future);
        fakeService.resetMetrics();

        container.read(videoListProvider.notifier).setKeyword('  Rust ');
        expect(container.read(videoListProvider.notifier).keyword, 'Rust');
        expect(fakeService.fetchCalls, isEmpty);
        expect(
          container.read(videoListProvider).requireValue.map((v) => v.videoId),
          ['v_user3', 'v_seed1'],
        );

        // Add user5 (whose title contains "Rust"): only user5 is fetched and
        // active keyword "Rust" still filters the merged list.
        await container
            .read(subscriptionsProvider.notifier)
            .addChannelById(user5, name: 'User 5');
        final afterAdd = await container.read(videoListProvider.future);
        expect(fakeService.fetchCalls, hasLength(1));
        expect(fakeService.fetchCalls.single.channelIds, [user5]);
        expect(afterAdd.map((v) => v.videoId), [
          'v_user5',
          'v_user3',
          'v_seed1',
        ]);

        // Remove user3: 0 fetch calls and keyword filter still active.
        fakeService.resetMetrics();
        await container
            .read(subscriptionsProvider.notifier)
            .removeChannel(user3);
        final afterRemove = await container.read(videoListProvider.future);
        expect(fakeService.fetchCalls, isEmpty);
        expect(afterRemove.map((v) => v.videoId), ['v_user5', 'v_seed1']);
      },
    );

    test(
      'failed fetch for newly added channel does not corrupt cache and preserves valid cached channels',
      () async {
        setSixInitialChannels();
        final fakeService = _FakeYoutubeService(
          videosByChannel: buildFixtureVideos(),
        );
        final container = createContainer(fakeService);

        final initial = await container.read(videoListProvider.future);
        expect(initial, hasLength(6));

        // Simulate failure when fetching newly added user5.
        fakeService.resetMetrics();
        fakeService.failingChannelIds.add(user5);
        await container
            .read(subscriptionsProvider.notifier)
            .addChannelById(user5, name: 'User 5');

        await expectLater(
          container.read(videoListProvider.future),
          throwsA(isA<YoutubeServiceException>()),
        );
        expect(fakeService.fetchCalls, hasLength(1));
        expect(fakeService.fetchCalls.single.channelIds, [user5]);

        // Removing the failed channel recovers immediately with 0 fetches
        // because the 6 valid channels stayed intact in the cache.
        fakeService.resetMetrics();
        await container
            .read(subscriptionsProvider.notifier)
            .removeChannel(user5);
        final recovered = await container.read(videoListProvider.future);
        expect(fakeService.fetchCalls, isEmpty);
        expect(recovered, hasLength(6));

        // Re-adding user5 now that the outage is over fetches only user5.
        fakeService.failingChannelIds.remove(user5);
        await container
            .read(subscriptionsProvider.notifier)
            .addChannelById(user5, name: 'User 5');
        final afterRetry = await container.read(videoListProvider.future);
        expect(fakeService.fetchCalls, hasLength(1));
        expect(fakeService.fetchCalls.single.channelIds, [user5]);
        expect(afterRetry, hasLength(7));
      },
    );

    test(
      'newly added channel with 0 videos is cached and not refetched on subsequent edits',
      () async {
        setSixInitialChannels();
        final fixtures = buildFixtureVideos()..[user5] = const [];
        final fakeService = _FakeYoutubeService(videosByChannel: fixtures);
        final container = createContainer(fakeService);

        await container.read(videoListProvider.future);
        fakeService.resetMetrics();

        await container
            .read(subscriptionsProvider.notifier)
            .addChannelById(user5, name: 'Empty Channel');
        final afterAdd = await container.read(videoListProvider.future);
        expect(fakeService.fetchCalls, hasLength(1));
        expect(fakeService.fetchCalls.single.channelIds, [user5]);
        expect(afterAdd, hasLength(6));

        // Removing another channel should not trigger a refetch for empty user5.
        fakeService.resetMetrics();
        await container
            .read(subscriptionsProvider.notifier)
            .removeChannel(user4);
        final afterRemove = await container.read(videoListProvider.future);
        expect(fakeService.fetchCalls, isEmpty);
        expect(afterRemove, hasLength(5));
      },
    );
  });
}

void main() {
  _dartFilterTests();
  _cacheTests();
}
