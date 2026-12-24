import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../src/rust/api/youtube.dart' as rust_api;

/// 包裝 flutter_rust_bridge 產生的 Rust API，
/// controller / view 不直接碰產生碼，錯誤也在這裡轉成一致的型別。
class YoutubeService {
  const YoutubeService();

  /// 由 channel ID 組 feed URL。`longOnly` 為 true 時用 UULF 播放清單排除 Shorts。
  static String feedUrlForChannel({
    required String channelId,
    required bool longOnly,
  }) {
    final id = channelId.trim();
    if (longOnly && id.startsWith('UC')) {
      final rest = id.substring(2);
      return 'https://www.youtube.com/feeds/videos.xml?playlist_id=UULF$rest';
    }
    return 'https://www.youtube.com/feeds/videos.xml?channel_id=$id';
  }

  /// 抓取多個頻道的最新影片（每頻道最新 15 支），合併、去重、依時間排序。
  ///
  /// [longOnly] 為 true 時用 UULF 播放清單，只看長片、排除 Shorts。
  Future<List<rust_api.Video>> fetchChannelVideos({
    required List<String> channelIds,
    required bool longOnly,
  }) async {
    if (channelIds.isEmpty) return const [];
    try {
      final feedUrls = [
        for (final id in channelIds)
          feedUrlForChannel(channelId: id, longOnly: longOnly),
      ];
      return await rust_api.fetchVideos(feedUrls: feedUrls, keyword: '');
    } catch (e) {
      throw YoutubeServiceException('抓取 YouTube feed 失敗：$e');
    }
  }

  /// 用頻道名稱或 `@handle` 搜尋頻道候選（Rust 端抓 YouTube 搜尋頁解析，
  /// 不需要 Google API / API key）。
  Future<List<rust_api.ChannelCandidate>> searchChannels(String query) async {
    try {
      return await rust_api.searchChannels(query: query);
    } catch (e) {
      throw YoutubeServiceException('搜尋頻道失敗：$e');
    }
  }

  /// 關鍵字過濾（標題 / 頻道 / 簡介，不分大小寫），在 Dart 端對已排序清單執行。
  ///
  /// 關鍵字為空或僅含空白時直接回傳原清單，不配置副本。
  List<rust_api.Video> filterVideos(
    List<rust_api.Video> videos,
    String keyword,
  ) {
    final lowerKeyword = keyword.trim().toLowerCase();
    if (lowerKeyword.isEmpty) return videos;
    return [
      for (final video in videos)
        if (video.title.toLowerCase().contains(lowerKeyword) ||
            video.channelName.toLowerCase().contains(lowerKeyword) ||
            video.description.toLowerCase().contains(lowerKeyword))
          video,
    ];
  }
}

class YoutubeServiceException implements Exception {
  const YoutubeServiceException(this.message);

  final String message;

  @override
  String toString() => message;
}

final youtubeServiceProvider = Provider<YoutubeService>(
  (ref) => const YoutubeService(),
);
