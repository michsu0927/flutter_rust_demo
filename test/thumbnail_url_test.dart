import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_demo/service/youtube_service.dart';
import 'package:flutter_rust_demo/src/rust/api/youtube.dart';
import 'package:flutter_rust_demo/utils/thumbnail_url.dart';
import 'package:flutter_rust_demo/view/channels_page.dart';
import 'package:flutter_rust_demo/view/video_list_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoNetworkHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    throw StateError('Unexpected network request during thumbnail test');
  }
}

class _FakeYoutubeService extends YoutubeService {
  const _FakeYoutubeService({
    this.videos = const [],
    this.candidates = const [],
  });

  final List<Video> videos;
  final List<ChannelCandidate> candidates;

  @override
  Future<List<Video>> fetchChannelVideos({
    required List<String> channelIds,
    required bool longOnly,
  }) async => videos;

  @override
  Future<List<Video>> filterVideos(List<Video> videos, String keyword) async =>
      videos;

  @override
  Future<List<ChannelCandidate>> searchChannels(String query) async =>
      candidates;
}

void main() {
  group('isSafeThumbnailUrl', () {
    test('accepts valid YouTube HTTPS CDN URLs', () {
      for (final url in const [
        'https://i.ytimg.com/vi/abcDEF12345/hqdefault.jpg',
        'https://i1.ytimg.com/vi/abcDEF12345/hqdefault.jpg',
        'https://i9.ytimg.com/vi/abcDEF12345/hqdefault.jpg',
        'https://yt3.ggpht.com/ytc/avatar=s176',
        'https://yt3.googleusercontent.com/ytc/avatar=s176',
        'https://i.ytimg.com:443/vi/abcDEF12345/hqdefault.jpg',
      ]) {
        expect(isSafeThumbnailUrl(url), isTrue, reason: 'should allow $url');
      }
    });

    test('rejects empty, cleartext, loopback, userinfo, and untrusted URLs', () {
      for (final url in const [
        '',
        '   ',
        'http://127.0.0.1:9999/marker.jpg',
        'http://i.ytimg.com/vi/abcDEF12345/hqdefault.jpg',
        '//yt3.ggpht.com/large.jpg',
        '//untrusted.example/marker.jpg',
        'https://127.0.0.1/marker.jpg',
        'https://untrusted.example/marker.jpg',
        'https://i.ytimg.com@untrusted.example/x.jpg',
        'https://@i.ytimg.com/x.jpg',
        'https://evil-ytimg.com/x.jpg',
        'https://i.ytimg.com.evil.example/x.jpg',
        'https://.ytimg.com/x.jpg',
        'https://ytimg.com/x.jpg',
        'https://i.ytimg.com:8443/x.jpg',
        'file:///etc/passwd',
        'https:///vi/abc/hqdefault.jpg',
      ]) {
        expect(isSafeThumbnailUrl(url), isFalse, reason: 'should reject $url');
      }
    });
  });

  group('Thumbnail widget guards', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets(
      '_VideoTile renders fallback icon without Image.network on rejected URLs',
      (tester) async {
        const untrustedVideos = [
          Video(
            videoId: 'v1',
            title: 'Loopback URL',
            channelId: 'UCuHHKbwC0TWjeqxbqdO-N_g',
            channelName: 'PanSci',
            published: '2026-12-18T10:00:00+00:00',
            thumbnailUrl: 'http://127.0.0.1:9999/marker.jpg',
            description: '',
            url: 'https://www.youtube.com/watch?v=v1',
          ),
          Video(
            videoId: 'v2',
            title: 'Userinfo URL',
            channelId: 'UCuHHKbwC0TWjeqxbqdO-N_g',
            channelName: 'PanSci',
            published: '2026-12-18T09:00:00+00:00',
            thumbnailUrl: 'https://i.ytimg.com@untrusted.example/x.jpg',
            description: '',
            url: 'https://www.youtube.com/watch?v=v2',
          ),
          Video(
            videoId: 'v3',
            title: 'Empty URL',
            channelId: 'UCuHHKbwC0TWjeqxbqdO-N_g',
            channelName: 'PanSci',
            published: '2026-12-18T08:00:00+00:00',
            thumbnailUrl: '',
            description: '',
            url: 'https://www.youtube.com/watch?v=v3',
          ),
        ];

        await HttpOverrides.runZoned(() async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                youtubeServiceProvider.overrideWithValue(
                  const _FakeYoutubeService(videos: untrustedVideos),
                ),
              ],
              child: const MaterialApp(home: VideoListPage()),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.byType(Image), findsNothing);
          expect(
            find.byIcon(Icons.ondemand_video_outlined),
            findsNWidgets(untrustedVideos.length),
          );
        }, createHttpClient: _NoNetworkHttpOverrides().createHttpClient);
      },
    );

    testWidgets(
      '_CandidateTile renders fallback icon without NetworkImage on rejected URLs',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1400);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() {
          tester.view.resetPhysicalSize();
          tester.view.resetDevicePixelRatio();
        });

        const untrustedCandidates = [
          ChannelCandidate(
            channelId: 'UCaaaaaaaaaaaaaaaaaaaaaa',
            title: 'Loopback Channel',
            handle: '@loopback',
            description: 'desc',
            thumbnailUrl: 'http://127.0.0.1:9999/marker.jpg',
            subscriberText: '1K',
          ),
          ChannelCandidate(
            channelId: 'UCbbbbbbbbbbbbbbbbbbbbbb',
            title: 'Arbitrary Host Channel',
            handle: '@evil',
            description: 'desc',
            thumbnailUrl: 'https://untrusted.example/avatar.jpg',
            subscriberText: '2K',
          ),
          ChannelCandidate(
            channelId: 'UCcccccccccccccccccccccc',
            title: 'Empty Thumbnail Channel',
            handle: '@empty',
            description: 'desc',
            thumbnailUrl: '',
            subscriberText: '3K',
          ),
        ];

        await HttpOverrides.runZoned(() async {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                youtubeServiceProvider.overrideWithValue(
                  const _FakeYoutubeService(candidates: untrustedCandidates),
                ),
              ],
              child: const MaterialApp(home: ChannelsPage()),
            ),
          );
          await tester.pumpAndSettle();

          await tester.enterText(find.byType(TextField), 'test');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();

          final avatars = tester
              .widgetList<CircleAvatar>(find.byType(CircleAvatar))
              .toList();
          expect(avatars, hasLength(untrustedCandidates.length));
          for (final avatar in avatars) {
            expect(avatar.backgroundImage, isNull);
          }
          expect(
            find.byIcon(Icons.smart_display_outlined),
            findsNWidgets(untrustedCandidates.length),
          );
        }, createHttpClient: _NoNetworkHttpOverrides().createHttpClient);
      },
    );
  });
}
