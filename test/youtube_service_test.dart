import 'package:flutter_rust_demo/service/youtube_service.dart';
import 'package:flutter_rust_demo/src/rust/api/youtube.dart';
import 'package:flutter_rust_demo/src/rust/frb_generated.dart';
import 'package:flutter_test/flutter_test.dart';

class _RecordingRustLibApi implements RustLibApi {
  int feedUrlForChannelCalls = 0;
  int feedUrlForPlaylistCalls = 0;
  int fetchVideosCalls = 0;
  int mergeAndFilterCalls = 0;
  int parseFeedCalls = 0;
  int searchChannelsCalls = 0;

  List<String>? lastFeedUrls;
  String? lastFetchKeyword;

  List<Video> fetchVideosResult = const [];
  Object? fetchVideosError;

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
    feedUrlForPlaylistCalls++;
    throw StateError('feedUrlForPlaylist FFI should not be called');
  }

  @override
  Future<List<Video>> crateApiYoutubeFetchVideos({
    required List<String> feedUrls,
    required String keyword,
  }) async {
    fetchVideosCalls++;
    lastFeedUrls = feedUrls;
    lastFetchKeyword = keyword;
    if (fetchVideosError != null) {
      throw fetchVideosError!;
    }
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
    parseFeedCalls++;
    throw UnimplementedError();
  }

  @override
  Future<List<ChannelCandidate>> crateApiYoutubeSearchChannels({
    required String query,
  }) async {
    searchChannelsCalls++;
    return const [];
  }
}

Video _makeVideo({
  required String id,
  required String title,
  required String channelName,
  required String published,
  String description = '',
  String channelId = 'UCuHHKbwC0TWjeqxbqdO-N_g',
}) {
  return Video(
    videoId: id,
    title: title,
    channelId: channelId,
    channelName: channelName,
    published: published,
    thumbnailUrl: 'https://i.ytimg.com/vi/$id/hqdefault.jpg',
    description: description,
    viewCount: 100,
    likeCount: 10,
    url: 'https://www.youtube.com/watch?v=$id',
  );
}

void main() {
  group('YoutubeService.feedUrlForChannel parity with Rust', () {
    test('formats UC channel ID with longOnly: false', () {
      expect(
        YoutubeService.feedUrlForChannel(
          channelId: 'UCuHHKbwC0TWjeqxbqdO-N_g',
          longOnly: false,
        ),
        'https://www.youtube.com/feeds/videos.xml?channel_id=UCuHHKbwC0TWjeqxbqdO-N_g',
      );
    });

    test('replaces leading UC with UULF playlist when longOnly: true', () {
      expect(
        YoutubeService.feedUrlForChannel(
          channelId: 'UCuHHKbwC0TWjeqxbqdO-N_g',
          longOnly: true,
        ),
        'https://www.youtube.com/feeds/videos.xml?playlist_id=UULFuHHKbwC0TWjeqxbqdO-N_g',
      );
    });

    test('keeps channel_id format for non-UC IDs even when longOnly: true', () {
      expect(
        YoutubeService.feedUrlForChannel(
          channelId: 'AB1234567890',
          longOnly: true,
        ),
        'https://www.youtube.com/feeds/videos.xml?channel_id=AB1234567890',
      );
      expect(
        YoutubeService.feedUrlForChannel(
          channelId: 'AB1234567890',
          longOnly: false,
        ),
        'https://www.youtube.com/feeds/videos.xml?channel_id=AB1234567890',
      );
      // Case-sensitive strip_prefix("UC") parity
      expect(
        YoutubeService.feedUrlForChannel(
          channelId: 'uc1234567890',
          longOnly: true,
        ),
        'https://www.youtube.com/feeds/videos.xml?channel_id=uc1234567890',
      );
    });

    test('trims leading and trailing whitespace before prefix check', () {
      expect(
        YoutubeService.feedUrlForChannel(
          channelId: '  \tUCuHHKbwC0TWjeqxbqdO-N_g\n  ',
          longOnly: true,
        ),
        'https://www.youtube.com/feeds/videos.xml?playlist_id=UULFuHHKbwC0TWjeqxbqdO-N_g',
      );
      expect(
        YoutubeService.feedUrlForChannel(
          channelId: '  UCFtEEv80fQVKkD4h1PF-Xqw  ',
          longOnly: false,
        ),
        'https://www.youtube.com/feeds/videos.xml?channel_id=UCFtEEv80fQVKkD4h1PF-Xqw',
      );
    });
  });

    test('percent-encodes non-unreserved characters like Rust', () {
      expect(
        YoutubeService.feedUrlForChannel(channelId: 'UC a&b#c', longOnly: false),
        'https://www.youtube.com/feeds/videos.xml?channel_id=UC%20a%26b%23c',
      );
      expect(
        YoutubeService.feedUrlForChannel(channelId: 'UC泛科學', longOnly: true),
        'https://www.youtube.com/feeds/videos.xml?playlist_id=UULF%E6%B3%9B%E7%A7%91%E5%AD%B8',
      );
    });
  });

  group('YoutubeService.filterVideos parity with Rust', () {
    const service = YoutubeService();
    final sampleVideos = [
      _makeVideo(
        id: 'xyzXYZ98765',
        title: 'Azure AI Foundry Deep Dive',
        channelName: 'Microsoft',
        published: '2026-12-18T08:30:00+00:00',
        description: 'Build cloud agents with Rust and Flutter.',
        channelId: 'UCFtEEv80fQVKkD4h1PF-Xqw',
      ),
      _makeVideo(
        id: 'abcDEF12345',
        title: '黑洞 & 時間膨脹',
        channelName: 'PanSci 泛科學',
        published: '2026-12-17T10:00:00+00:00',
        description: '用相對論解釋黑洞附近的時間。',
      ),
      _makeVideo(
        id: 'midMID55555',
        title: 'Weekly Science Digest',
        channelName: 'PanSci 泛科學',
        published: '2026-12-16T12:00:00+00:00',
        description: 'Covers Quantum computing and AZURE cloud telemetry.',
      ),
    ];

    test('empty or whitespace keyword still dedupes and sorts by published', () {
      final shuffled = [sampleVideos[2], sampleVideos[0], sampleVideos[1], sampleVideos[0]];
      for (final keyword in ['', '   \t\n ']) {
        final result = service.filterVideos(shuffled, keyword);
        expect(result.map((v) => v.videoId), [
          'xyzXYZ98765',
          'abcDEF12345',
          'midMID55555',
        ]);
      }
    });

    test('matches title case-insensitively and preserves order', () {
      final result = service.filterVideos(sampleVideos, 'azure');
      expect(result.map((v) => v.videoId), ['xyzXYZ98765', 'midMID55555']);
    });

    test('matches channelName including CJK text', () {
      final result = service.filterVideos(sampleVideos, '泛科學');
      expect(result.map((v) => v.videoId), ['abcDEF12345', 'midMID55555']);
    });

    test('matches description case-insensitively and trims keyword', () {
      final result = service.filterVideos(sampleVideos, '  相對論  ');
      expect(result.map((v) => v.videoId), ['abcDEF12345']);

      final asciiDesc = service.filterVideos(sampleVideos, 'FLUTTER');
      expect(asciiDesc.map((v) => v.videoId), ['xyzXYZ98765']);
    });

    test('returns empty list when no video matches', () {
      final result = service.filterVideos(sampleVideos, 'nonexistent-term');
      expect(result, isEmpty);
    });
  });

  group('YoutubeService FFI call count regression tests', () {
    late _RecordingRustLibApi mockApi;
    const service = YoutubeService();

    setUp(() {
      mockApi = _RecordingRustLibApi();
      RustLib.initMock(api: mockApi);
    });

    tearDown(() {
      RustLib.dispose();
    });

    test(
      'fetchChannelVideos with 7 channels calls fetchVideos once and feedUrlForChannel zero times',
      () async {
        final channelIds = [
          'UCuHHKbwC0TWjeqxbqdO-N_g',
          'UCFtEEv80fQVKkD4h1PF-Xqw',
          'UC0000000000000000000001',
          'UC0000000000000000000002',
          'UC0000000000000000000003',
          'UC0000000000000000000004',
          'UC0000000000000000000005',
        ];
        final expectedVideos = [
          _makeVideo(
            id: 'v1',
            title: 'Video 1',
            channelName: 'Chan 1',
            published: '2026-12-18T10:00:00+00:00',
          ),
        ];
        mockApi.fetchVideosResult = expectedVideos;

        final result = await service.fetchChannelVideos(
          channelIds: channelIds,
          longOnly: true,
        );

        expect(result, expectedVideos);
        expect(mockApi.feedUrlForChannelCalls, 0);
        expect(mockApi.fetchVideosCalls, 1);
        expect(mockApi.mergeAndFilterCalls, 0);
        expect(mockApi.lastFetchKeyword, '');
        expect(mockApi.lastFeedUrls, [
          'https://www.youtube.com/feeds/videos.xml?playlist_id=UULFuHHKbwC0TWjeqxbqdO-N_g',
          'https://www.youtube.com/feeds/videos.xml?playlist_id=UULFFtEEv80fQVKkD4h1PF-Xqw',
          'https://www.youtube.com/feeds/videos.xml?playlist_id=UULF0000000000000000000001',
          'https://www.youtube.com/feeds/videos.xml?playlist_id=UULF0000000000000000000002',
          'https://www.youtube.com/feeds/videos.xml?playlist_id=UULF0000000000000000000003',
          'https://www.youtube.com/feeds/videos.xml?playlist_id=UULF0000000000000000000004',
          'https://www.youtube.com/feeds/videos.xml?playlist_id=UULF0000000000000000000005',
        ]);
      },
    );

    test('fetchChannelVideos with empty list makes zero FFI calls', () async {
      final result = await service.fetchChannelVideos(
        channelIds: const [],
        longOnly: false,
      );

      expect(result, isEmpty);
      expect(mockApi.feedUrlForChannelCalls, 0);
      expect(mockApi.fetchVideosCalls, 0);
      expect(mockApi.mergeAndFilterCalls, 0);
    });

    test('fetchChannelVideos wraps Rust errors in YoutubeServiceException', () {
      mockApi.fetchVideosError = Exception('network timeout');

      expect(
        () => service.fetchChannelVideos(
          channelIds: const ['UCuHHKbwC0TWjeqxbqdO-N_g'],
          longOnly: false,
        ),
        throwsA(
          isA<YoutubeServiceException>().having(
            (e) => e.message,
            'message',
            contains('抓取 YouTube feed 失敗：'),
          ),
        ),
      );
    });

    test('filterVideos never calls mergeAndFilter FFI', () {
      final videos = [
        _makeVideo(
          id: 'v1',
          title: 'Hello Rust',
          channelName: 'Demo',
          published: '2026-12-18T10:00:00+00:00',
        ),
      ];

      expect(service.filterVideos(videos, '').map((v) => v.videoId), ['v1']);
      expect(service.filterVideos(videos, 'rust'), hasLength(1));
      expect(mockApi.mergeAndFilterCalls, 0);
      expect(mockApi.feedUrlForChannelCalls, 0);
      expect(mockApi.fetchVideosCalls, 0);
    });
  });
}
