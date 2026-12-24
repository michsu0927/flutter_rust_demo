import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../service/youtube_service.dart';
import '../src/rust/api/youtube.dart';
import 'subscriptions_controller.dart';

/// 影片清單狀態：依 channelId 快取各訂閱頻道的 feed 影片，
/// 訂閱增刪時僅增量抓取新頻道或就地移除已刪頻道；
/// 關鍵字過濾在 Rust 端對快取清單執行（不重新抓 feed）。
class VideoListController extends AsyncNotifier<List<Video>> {
  String _keyword = '';
  final Map<String, List<Video>> _videosByChannel = {};
  bool? _cachedLongOnly;
  int _buildGeneration = 0;

  String get keyword => _keyword;

  @override
  Future<List<Video>> build() async {
    final generation = ++_buildGeneration;
    final subscriptionsFuture = ref.watch(subscriptionsProvider.future);
    final longOnlyFuture = ref.watch(longOnlyProvider.future);
    final service = ref.watch(youtubeServiceProvider);

    final subscriptions = await subscriptionsFuture;
    final longOnly = await longOnlyFuture;
    if (generation != _buildGeneration) return const [];

    final activeIds = subscriptions.map((c) => c.channelId).toSet();

    if (_cachedLongOnly != longOnly) {
      _videosByChannel.clear();
      _cachedLongOnly = null;
    }

    _videosByChannel.removeWhere((id, _) => !activeIds.contains(id));

    final addedIds = [
      for (final id in activeIds)
        if (!_videosByChannel.containsKey(id)) id,
    ];

    if (addedIds.isNotEmpty) {
      final fetched = await service.fetchChannelVideos(
        channelIds: addedIds,
        longOnly: longOnly,
      );
      if (generation != _buildGeneration) return const [];

      final grouped = <String, List<Video>>{
        for (final id in addedIds) id: <Video>[],
      };
      for (final video in fetched) {
        grouped[video.channelId]?.add(video);
      }
      for (final id in addedIds) {
        _videosByChannel[id] = grouped[id]!;
      }
    }

    _cachedLongOnly = longOnly;
    return service.filterVideos(_flattenCachedVideos(activeIds), _keyword);
  }

  List<Video> _flattenCachedVideos([Iterable<String>? activeIds]) {
    final ids = activeIds ?? _videosByChannel.keys;
    return [for (final id in ids) ...?_videosByChannel[id]];
  }

  /// 清空快取並重新抓取所有訂閱頻道的 feed。
  Future<void> refresh() async {
    _buildGeneration++;
    _videosByChannel.clear();
    _cachedLongOnly = null;
    ref.invalidateSelf();
    await future;
  }

  /// 設定關鍵字並過濾目前清單（空字串 = 全部）。
  Future<void> setKeyword(String keyword) async {
    _keyword = keyword.trim();
    final service = ref.read(youtubeServiceProvider);
    state = AsyncData(
      await service.filterVideos(_flattenCachedVideos(), _keyword),
    );
  }
}

final videoListProvider =
    AsyncNotifierProvider<VideoListController, List<Video>>(
      VideoListController.new,
    );
