import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_demo/controller/video_list_controller.dart';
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

void main() {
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

        expect(identical(videos, mockApi.fetchVideosResult), isTrue);
        expect(mockApi.feedUrlForChannelCalls, 0);
        expect(mockApi.fetchVideosCalls, 1);
        expect(mockApi.mergeAndFilterCalls, 0);
        expect(mockApi.lastFeedUrls, hasLength(7));
      },
    );

    test(
      'setKeyword filters in Dart with zero FFI calls and returns _allVideos directly when cleared',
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
        expect(identical(cleared, initial), isTrue);
        expect(notifier.keyword, '');

        notifier.setKeyword('');
        final empty = container.read(videoListProvider).value;
        expect(identical(empty, initial), isTrue);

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
