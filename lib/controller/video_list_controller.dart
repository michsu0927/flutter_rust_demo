import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../service/youtube_service.dart';
import '../src/rust/api/youtube.dart';
import 'subscriptions_controller.dart';

/// 影片清單狀態：抓取所有訂閱頻道的 feed 後合併排序，
/// 關鍵字過濾在 Dart 端對已抓取的清單執行（不重新抓 feed，也不跨 FFI）。
class VideoListController extends AsyncNotifier<List<Video>> {
  String _keyword = '';
  List<Video> _allVideos = const [];

  String get keyword => _keyword;

  @override
  Future<List<Video>> build() async {
    final subscriptions = await ref.watch(subscriptionsProvider.future);
    final longOnly = await ref.watch(longOnlyProvider.future);
    final service = ref.watch(youtubeServiceProvider);
    _allVideos = await service.fetchChannelVideos(
      channelIds: subscriptions.map((c) => c.channelId).toList(),
      longOnly: longOnly,
    );
    if (_keyword.isEmpty) return _allVideos;
    return service.filterVideos(_allVideos, _keyword);
  }

  /// 重新抓取所有 feed。
  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }

  /// 設定關鍵字並過濾目前清單（空字串 = 全部）。
  void setKeyword(String keyword) {
    _keyword = keyword.trim();
    if (_keyword.isEmpty) {
      state = AsyncData(_allVideos);
      return;
    }
    final service = ref.read(youtubeServiceProvider);
    state = AsyncData(service.filterVideos(_allVideos, _keyword));
  }
}

final videoListProvider =
    AsyncNotifierProvider<VideoListController, List<Video>>(
      VideoListController.new,
    );
