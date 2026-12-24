import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_demo/config/subscriptions_config.dart';
import 'package:flutter_rust_demo/controller/subscriptions_controller.dart';
import 'package:flutter_rust_demo/controller/video_list_controller.dart';
import 'package:flutter_rust_demo/service/youtube_service.dart';
import 'package:flutter_rust_demo/src/rust/api/youtube.dart';
import 'package:flutter_rust_demo/view/channels_page.dart';
import 'package:flutter_rust_demo/view/video_list_page.dart';
import 'package:flutter_rust_demo/view/widgets/accessible_status_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

class _StubVideoListController extends VideoListController {
  _StubVideoListController(this._loader);

  final Future<List<Video>> Function() _loader;

  @override
  Future<List<Video>> build() => _loader();
}

class _StubSubscriptionsController extends SubscriptionsController {
  _StubSubscriptionsController(this._loader);

  final Future<List<ChannelSubscription>> Function() _loader;

  @override
  Future<List<ChannelSubscription>> build() => _loader();
}

class _StubLongOnlyController extends LongOnlyController {
  @override
  Future<bool> build() async => false;
}

class _FakeYoutubeService extends YoutubeService {
  const _FakeYoutubeService(this._searchHandler);

  final Future<List<ChannelCandidate>> Function(String query) _searchHandler;

  @override
  Future<List<ChannelCandidate>> searchChannels(String query) =>
      _searchHandler(query);
}

void main() {
  group('VideoListPage accessibility', () {
    testWidgets(
      'announces loading spinner with semanticsLabel and liveRegion',
      (tester) async {
        final handle = tester.ensureSemantics();
        final completer = Completer<List<Video>>();
        try {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                videoListProvider.overrideWith(
                  () => _StubVideoListController(() => completer.future),
                ),
              ],
              child: const MaterialApp(home: VideoListPage()),
            ),
          );
          await tester.pump();

          final indicator = tester.widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          );
          expect(indicator.semanticsLabel, isNotNull);
          expect(indicator.semanticsLabel, isNotEmpty);

          final node = tester.getSemantics(
            find.byType(AccessibleLoadingIndicator),
          );
          expect(node.label, '正在載入影片');
          expect(node.flagsCollection.isLiveRegion, isTrue);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets(
      'announces error message in liveRegion without wrapping retry button',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                videoListProvider.overrideWith(
                  () => _StubVideoListController(
                    () => Future<List<Video>>.error('抓取 feed 失敗'),
                  ),
                ),
              ],
              child: const MaterialApp(home: VideoListPage()),
            ),
          );
          await tester.pumpAndSettle();

          final statusNode = tester.getSemantics(find.byType(LiveStatusRegion));
          expect(statusNode.label, '抓取 feed 失敗');
          expect(statusNode.flagsCollection.isLiveRegion, isTrue);

          final retryNode = tester.getSemantics(find.byType(FilledButton));
          expect(retryNode.label, '重試');
          expect(retryNode.flagsCollection.isLiveRegion, isFalse);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets('announces empty video list via liveRegion', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              videoListProvider.overrideWith(
                () => _StubVideoListController(() async => const []),
              ),
            ],
            child: const MaterialApp(home: VideoListPage()),
          ),
        );
        await tester.pumpAndSettle();

        final statusNode = tester.getSemantics(find.byType(LiveStatusRegion));
        expect(statusNode.label, '沒有影片。試著清除搜尋關鍵字，或到頻道設定新增頻道。');
        expect(statusNode.flagsCollection.isLiveRegion, isTrue);
      } finally {
        handle.dispose();
      }
    });
  });

  group('ChannelsPage accessibility', () {
    testWidgets(
      'announces subscription loading spinner with label and liveRegion',
      (tester) async {
        final handle = tester.ensureSemantics();
        final completer = Completer<List<ChannelSubscription>>();
        try {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                subscriptionsProvider.overrideWith(
                  () => _StubSubscriptionsController(() => completer.future),
                ),
                longOnlyProvider.overrideWith(_StubLongOnlyController.new),
              ],
              child: const MaterialApp(home: ChannelsPage()),
            ),
          );
          await tester.pump();

          final indicator = tester.widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          );
          expect(indicator.semanticsLabel, '正在載入訂閱頻道');

          final node = tester.getSemantics(
            find.byType(AccessibleLoadingIndicator),
          );
          expect(node.label, '正在載入訂閱頻道');
          expect(node.flagsCollection.isLiveRegion, isTrue);
        } finally {
          handle.dispose();
        }
      },
    );

    testWidgets('announces subscription error via liveRegion', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              subscriptionsProvider.overrideWith(
                () => _StubSubscriptionsController(
                  () => Future<List<ChannelSubscription>>.error('本機讀取失敗'),
                ),
              ),
              longOnlyProvider.overrideWith(_StubLongOnlyController.new),
            ],
            child: const MaterialApp(home: ChannelsPage()),
          ),
        );
        await tester.pumpAndSettle();

        final statusNode = tester.getSemantics(find.byType(LiveStatusRegion));
        expect(statusNode.label, '載入失敗：本機讀取失敗');
        expect(statusNode.flagsCollection.isLiveRegion, isTrue);
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
      'announces search progress, empty results, candidates count, and search errors via liveRegion',
      (tester) async {
        final handle = tester.ensureSemantics();
        late Completer<List<ChannelCandidate>> searchCompleter;
        try {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                subscriptionsProvider.overrideWith(
                  () => _StubSubscriptionsController(() async => seedChannels),
                ),
                longOnlyProvider.overrideWith(_StubLongOnlyController.new),
                youtubeServiceProvider.overrideWithValue(
                  _FakeYoutubeService((_) => searchCompleter.future),
                ),
              ],
              child: const MaterialApp(home: ChannelsPage()),
            ),
          );
          await tester.pumpAndSettle();

          // 1. Active search progress: button spinner has semanticsLabel (liveRegion: false)
          //    and sibling LiveStatusRegion announces search progress.
          searchCompleter = Completer<List<ChannelCandidate>>();
          await tester.enterText(find.byType(TextField), '泛科學');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();

          final spinner = tester.widget<CircularProgressIndicator>(
            find.byType(CircularProgressIndicator),
          );
          expect(spinner.semanticsLabel, '正在搜尋頻道');
          final spinnerWrapper = tester.widget<AccessibleLoadingIndicator>(
            find.byType(AccessibleLoadingIndicator),
          );
          expect(spinnerWrapper.liveRegion, isFalse);

          final progressNode = tester.getSemantics(
            find.byType(LiveStatusRegion),
          );
          expect(progressNode.label, '正在搜尋「泛科學」…');
          expect(progressNode.flagsCollection.isLiveRegion, isTrue);

          // 2. Search results found: heading announces count via liveRegion;
          //    candidate ListTile stays outside liveRegion.
          searchCompleter.complete(const [
            ChannelCandidate(
              channelId: 'UCtest000000000000000001',
              title: '測試頻道一',
              handle: '@test1',
              description: '測試簡介',
              thumbnailUrl: '',
              subscriberText: '10萬位訂閱者',
            ),
            ChannelCandidate(
              channelId: 'UCtest000000000000000002',
              title: '測試頻道二',
              handle: '@test2',
              description: '',
              thumbnailUrl: '',
              subscriberText: '',
            ),
          ]);
          await tester.pumpAndSettle();

          final resultsNode = tester.getSemantics(
            find.byType(LiveStatusRegion),
          );
          expect(resultsNode.label, '找到 2 個搜尋結果');
          expect(resultsNode.flagsCollection.isLiveRegion, isTrue);

          final candidateTileNode = tester.getSemantics(
            find.widgetWithText(ListTile, '測試頻道一'),
          );
          expect(candidateTileNode.flagsCollection.isLiveRegion, isFalse);

          // 3. Empty search results: empty message announced via liveRegion.
          searchCompleter = Completer<List<ChannelCandidate>>();
          await tester.enterText(find.byType(TextField), '不存在的頻道');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          searchCompleter.complete(const []);
          await tester.pumpAndSettle();

          final emptyNode = tester.getSemantics(find.byType(LiveStatusRegion));
          expect(
            emptyNode.label,
            '找不到符合「不存在的頻道」的頻道，請換個關鍵字，或貼 channel ID / 頻道網址直接新增。',
          );
          expect(emptyNode.flagsCollection.isLiveRegion, isTrue);

          // 4. Search error: bound to TextField errorText with focus on the field.
          searchCompleter = Completer<List<ChannelCandidate>>();
          await tester.enterText(find.byType(TextField), '觸發錯誤');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pump();
          searchCompleter.completeError(
            const YoutubeServiceException('搜尋頻道失敗：逾時'),
          );
          await tester.pumpAndSettle();

          final textField = tester.widget<TextField>(find.byType(TextField));
          expect(textField.decoration?.errorText, contains('搜尋失敗：搜尋頻道失敗：逾時'));
          expect(textField.focusNode?.hasFocus, isTrue);
        } finally {
          handle.dispose();
        }
      },
    );
  });
}
