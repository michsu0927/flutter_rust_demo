import 'dart:convert';

import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_demo/service/youtube_service.dart';
import 'package:flutter_rust_demo/src/rust/api/youtube.dart';
import 'package:flutter_rust_demo/view/channels_page.dart';
import 'package:flutter_rust_demo/view/video_list_page.dart';
import 'package:flutter_rust_demo/view/widgets/accessible_controls.dart';
import 'package:flutter_rust_demo/view/widgets/accessible_media.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeYoutubeService extends YoutubeService {
  const _FakeYoutubeService({
    this.videos = const [],
    this.candidates = const [],
    this.fetchError,
  });

  final List<Video> videos;
  final List<ChannelCandidate> candidates;
  final Object? fetchError;

  @override
  Future<List<Video>> fetchChannelVideos({
    required List<String> channelIds,
    required bool longOnly,
  }) async {
    if (fetchError != null) throw fetchError!;
    return videos;
  }

  @override
  Future<List<Video>> filterVideos(List<Video> videos, String keyword) async {
    if (keyword.isEmpty) return videos;
    final lower = keyword.toLowerCase();
    return videos
        .where(
          (v) =>
              v.title.toLowerCase().contains(lower) ||
              v.channelName.toLowerCase().contains(lower) ||
              v.description.toLowerCase().contains(lower),
        )
        .toList();
  }

  @override
  Future<List<ChannelCandidate>> searchChannels(String query) async {
    return candidates;
  }
}

List<SemanticsNode> _collectSemanticsNodes(SemanticsNode root) {
  final nodes = <SemanticsNode>[root];
  root.visitChildren((child) {
    nodes.addAll(_collectSemanticsNodes(child));
    return true;
  });
  return nodes;
}

bool _isExcludedFromSemantics(WidgetTester tester, Finder finder) {
  return find
      .ancestor(of: finder, matching: find.byType(ExcludeSemantics))
      .evaluate()
      .isNotEmpty;
}

void main() {
  group('VideoListPage semantics', () {
    testWidgets(
      'excludes thumbnail, fallback icon, and search icon; merges _VideoTile into one tappable row',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final semantics = tester.ensureSemantics();
        try {
          final sampleVideos = [
            const Video(
              videoId: 'abc123',
              title: '科學解密：為什麼天空是藍色的',
              channelId: 'UCuHHKbwC0TWjeqxbqdO-N_g',
              channelName: 'PanSci 泛科學',
              published: '2026-12-20T08:00:00+00:00',
              thumbnailUrl: 'https://example.com/thumb1.jpg',
              description: '大氣散射原理',
              viewCount: 15200,
              url: 'https://www.youtube.com/watch?v=abc123',
            ),
          ];

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                youtubeServiceProvider.overrideWithValue(
                  _FakeYoutubeService(videos: sampleVideos),
                ),
              ],
              child: const MaterialApp(home: VideoListPage()),
            ),
          );
          await tester.pumpAndSettle();

          // SearchBar decorative leading icon is excluded from semantics.
          final searchIcon = find.descendant(
            of: find.byType(SearchBar),
            matching: find.byIcon(Icons.search),
          );
          expect(searchIcon, findsOneWidget);
          expect(_isExcludedFromSemantics(tester, searchIcon), isTrue);

          // Image.network sets excludeFromSemantics: true.
          final imageFinder = find.byType(Image);
          expect(imageFinder, findsOneWidget);
          final imageWidget = tester.widget<Image>(imageFinder);
          expect(imageWidget.excludeFromSemantics, isTrue);

          // Fallback icon rendered when HTTP fails in widget tests is excluded.
          final fallbackIcon = find.byIcon(Icons.ondemand_video_outlined);
          expect(fallbackIcon, findsOneWidget);
          expect(_isExcludedFromSemantics(tester, fallbackIcon), isTrue);

          // Zero image semantics nodes anywhere in the semantics tree.
          final rootNode = tester.getSemantics(find.byType(MaterialApp));
          final allNodes = _collectSemanticsNodes(rootNode);
          expect(
            allNodes.where((n) => n.getSemanticsData().flagsCollection.isImage),
            isEmpty,
          );

          // _VideoTile merges title + subtitle into a single tappable node with
          // no child focus stops.
          final tileFinder = find.byType(ListTile);
          expect(tileFinder, findsOneWidget);
          final tileNode = tester.getSemantics(tileFinder);
          final tileData = tileNode.getSemanticsData();
          expect(tileData.label, contains('科學解密：為什麼天空是藍色的'));
          expect(tileData.label, contains('PanSci 泛科學'));
          expect(tileData.label, contains('2026-12-20'));
          expect(tileData.label, contains('觀看 1.5 萬'));
          expect(tileData.hasAction(SemanticsAction.tap), isTrue);
          expect(tileNode.childrenCount, 0);

          // AppBar interactive IconButtons retain their semantic tooltips.
          final refreshButton = find.byTooltip('重新整理');
          expect(refreshButton, findsOneWidget);
          expect(
            tester.getSemantics(refreshButton).getSemanticsData().tooltip,
            '重新整理',
          );
          final channelsButton = find.byTooltip('頻道設定');
          expect(channelsButton, findsOneWidget);
          expect(
            tester.getSemantics(channelsButton).getSemanticsData().tooltip,
            '頻道設定',
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'excludes decorative offline icon in _ErrorView while keeping error message and retry button accessible',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                youtubeServiceProvider.overrideWithValue(
                  const _FakeYoutubeService(
                    fetchError: YoutubeServiceException('無法連線至網路'),
                  ),
                ),
              ],
              child: const MaterialApp(home: VideoListPage()),
            ),
          );
          await tester.pumpAndSettle();

          final cloudIcon = find.byIcon(Icons.cloud_off_outlined);
          expect(cloudIcon, findsOneWidget);
          expect(_isExcludedFromSemantics(tester, cloudIcon), isTrue);

          expect(find.bySemanticsLabel('無法連線至網路'), findsOneWidget);
          final retryNode = tester.getSemantics(find.text('重試'));
          expect(retryNode.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        } finally {
          semantics.dispose();
        }
      },
    );
  });

  group('ChannelsPage semantics', () {
    testWidgets(
      'excludes decorative icons in subscribed rows and search button while keeping trailing delete IconButton independently focusable',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'user_channels_v2': jsonEncode([
            {
              'name': 'Flutter 官方',
              'channelId': 'UCwXdFgeE9KYzlDdR7TG9cMw',
            },
          ]),
        });
        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                youtubeServiceProvider.overrideWithValue(
                  const _FakeYoutubeService(),
                ),
              ],
              child: const MaterialApp(home: ChannelsPage()),
            ),
          );
          await tester.pumpAndSettle();

          // Leading decorative icons on subscribed rows are excluded.
          final pinIcons = find.byIcon(Icons.push_pin_outlined);
          expect(pinIcons, findsNWidgets(2));
          for (final element in pinIcons.evaluate()) {
            expect(
              _isExcludedFromSemantics(tester, find.byWidget(element.widget)),
              isTrue,
            );
          }

          final personIcon = find.byIcon(Icons.person_outline);
          expect(personIcon, findsOneWidget);
          expect(_isExcludedFromSemantics(tester, personIcon), isTrue);

          // Search icon inside FilledButton.icon is excluded.
          final buttonSearchIcon = find.byIcon(Icons.search);
          expect(buttonSearchIcon, findsOneWidget);
          expect(_isExcludedFromSemantics(tester, buttonSearchIcon), isTrue);

          // Seed channel preserves its '預設' status chip text.
          expect(find.bySemanticsLabel('預設'), findsNWidgets(2));

          // User channel row is NOT wrapped in MergeSemantics, so trailing
          // delete IconButton remains an independent focusable/tappable node.
          final userTile = find.widgetWithText(ListTile, 'Flutter 官方');
          expect(userTile, findsOneWidget);
          expect(
            find.ancestor(of: userTile, matching: find.byType(MergeSemantics)),
            findsNothing,
          );

          final deleteButton = find.ancestor(
            of: find.byIcon(Icons.delete_outline),
            matching: find.byType(LabeledIconButton),
          );
          expect(deleteButton, findsOneWidget);
          final deleteNode = tester.getSemantics(deleteButton);
          final deleteData = deleteNode.getSemanticsData();
          expect(deleteData.label, '刪除 Flutter 官方');
          expect(deleteData.tooltip, isEmpty);
          expect(deleteData.hasAction(SemanticsAction.tap), isTrue);

          // SwitchListTile retains its toggle semantics.
          final switchTile = find.byType(SwitchListTile);
          expect(switchTile, findsOneWidget);
          expect(
            tester
                .getSemantics(switchTile)
                .getSemanticsData()
                .hasAction(SemanticsAction.tap),
            isTrue,
          );
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'excludes avatar, fallback icon, and add icon in _CandidateTile and merges each candidate row cleanly',
      (tester) async {
        tester.view.physicalSize = const Size(800, 1600);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.reset);

        SharedPreferences.setMockInitialValues({});
        final semantics = tester.ensureSemantics();
        try {
          const candidates = [
            ChannelCandidate(
              channelId: 'UCwXdFgeE9KYzlDdR7TG9cMw',
              title: 'Flutter',
              handle: '@flutterdev',
              description: 'Official Flutter channel',
              thumbnailUrl: 'https://example.com/flutter.png',
              subscriberText: '60萬位訂閱者',
            ),
            ChannelCandidate(
              channelId: 'UC_fallback_channel_000001',
              title: 'No Avatar Channel',
              handle: '@noavatar',
              description: 'Uses fallback icon',
              thumbnailUrl: '',
              subscriberText: '1萬位訂閱者',
            ),
            ChannelCandidate(
              channelId: 'UCuHHKbwC0TWjeqxbqdO-N_g',
              title: 'PanSci 泛科學',
              handle: '@PanSci',
              description: 'Already subscribed seed channel',
              thumbnailUrl: '',
              subscriberText: '80萬位訂閱者',
            ),
          ];

          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                youtubeServiceProvider.overrideWithValue(
                  const _FakeYoutubeService(candidates: candidates),
                ),
              ],
              child: const MaterialApp(home: ChannelsPage()),
            ),
          );
          await tester.pumpAndSettle();

          // Enter query and trigger search.
          await tester.enterText(find.byType(TextField), 'flutter');
          await tester.tap(find.textContaining('搜尋 / 新增'));
          await tester.pumpAndSettle();

          // All CircleAvatars, fallback icons, and add icons are excluded.
          final avatars = find.byType(CircleAvatar);
          expect(avatars, findsNWidgets(3));
          for (final element in avatars.evaluate()) {
            expect(
              _isExcludedFromSemantics(tester, find.byWidget(element.widget)),
              isTrue,
            );
          }

          final fallbackIcons = find.byIcon(Icons.smart_display_outlined);
          expect(fallbackIcons, findsNWidgets(2));
          for (final element in fallbackIcons.evaluate()) {
            expect(
              _isExcludedFromSemantics(tester, find.byWidget(element.widget)),
              isTrue,
            );
          }

          final addIcons = find.byIcon(Icons.add_circle_outline);
          expect(addIcons, findsNWidgets(2));
          for (final element in addIcons.evaluate()) {
            expect(
              _isExcludedFromSemantics(tester, find.byWidget(element.widget)),
              isTrue,
            );
          }

          // Zero image semantics nodes in the entire tree.
          final rootNode = tester.getSemantics(find.byType(MaterialApp));
          final allNodes = _collectSemanticsNodes(rootNode);
          expect(
            allNodes.where((n) => n.getSemanticsData().flagsCollection.isImage),
            isEmpty,
          );

          // Unsubscribed candidate tile merges into one tappable row.
          final flutterTile = find.ancestor(
            of: find.widgetWithText(ListTile, 'Flutter'),
            matching: find.byType(MergeSemantics),
          );
          expect(flutterTile, findsOneWidget);
          final flutterNode = tester.getSemantics(flutterTile);
          final flutterData = flutterNode.getSemanticsData();
          expect(flutterData.label, contains('加入訂閱：Flutter'));
          expect(flutterData.label, contains('Flutter'));
          expect(flutterData.label, contains('@flutterdev'));
          expect(flutterData.label, contains('60萬位訂閱者'));
          expect(flutterData.label, contains('Official Flutter channel'));
          expect(flutterData.hasAction(SemanticsAction.tap), isTrue);
          expect(flutterNode.mergeAllDescendantsIntoThisNode, isTrue);
          flutterNode.visitChildren((child) {
            expect(child.isMergedIntoParent, isTrue);
            return true;
          });

          // Already-subscribed candidate tile merges title, subtitle, and '已訂閱'
          // into a single non-tappable semantics node.
          final subscribedCandidateTile = find.ancestor(
            of: find.text('已訂閱'),
            matching: find.byType(MergeSemantics),
          );
          expect(subscribedCandidateTile, findsOneWidget);
          final subscribedNode = tester.getSemantics(subscribedCandidateTile);
          final subscribedData = subscribedNode.getSemanticsData();
          expect(subscribedData.label, contains('PanSci 泛科學'));
          expect(subscribedData.label, contains('@PanSci'));
          expect(subscribedData.label, contains('已訂閱'));
          expect(subscribedData.hasAction(SemanticsAction.tap), isFalse);
          expect(subscribedNode.mergeAllDescendantsIntoThisNode, isTrue);
          subscribedNode.visitChildren((child) {
            expect(child.isMergedIntoParent, isTrue);
            return true;
          });

          // DecorativeAvatar helper is used directly.
          expect(find.byType(DecorativeAvatar), findsNWidgets(3));
        } finally {
          semantics.dispose();
        }
      },
    );
  });
}
