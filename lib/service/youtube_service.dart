import 'dart:convert';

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
      return 'https://www.youtube.com/feeds/videos.xml?playlist_id=UULF${_percentEncode(rest)}';
    }
    return 'https://www.youtube.com/feeds/videos.xml?channel_id=${_percentEncode(id)}';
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

  /// 依 videoId 去重、關鍵字過濾（標題 / 頻道 / 簡介，不分大小寫）、
  /// 依 published 由新到舊排序，在 Dart 端執行（與 Rust `merge_and_filter` 同語意）。
  ///
  /// 關鍵字為空或僅含空白時不過濾，但仍去重與排序。
  List<rust_api.Video> filterVideos(
    List<rust_api.Video> videos,
    String keyword,
  ) {
    final lowerKeyword = keyword.trim().toLowerCase();
    final seen = <String>{};
    final filtered = <(int, rust_api.Video)>[];
    for (var i = 0; i < videos.length; i++) {
      final video = videos[i];
      if (!seen.add(video.videoId)) continue;
      if (lowerKeyword.isNotEmpty &&
          !video.title.toLowerCase().contains(lowerKeyword) &&
          !video.channelName.toLowerCase().contains(lowerKeyword) &&
          !video.description.toLowerCase().contains(lowerKeyword)) {
        continue;
      }
      filtered.add((i, video));
    }
    // published 是 RFC 3339（同為 +00:00），字串排序即時間排序；
    // 同時間以原始順序為次序（對齊 Rust sort_by 的穩定排序）。
    filtered.sort((a, b) {
      final byPublished = b.$2.published.compareTo(a.$2.published);
      return byPublished != 0 ? byPublished : a.$1.compareTo(b.$1);
    });
    return [for (final entry in filtered) entry.$2];
  }
}

/// Percent-encode，與 Rust 端 `percent_encode` 同規則：
/// 僅保留 ASCII 英數與 `-_.~`，其餘 UTF-8 byte 以 `%XX` 表示。
String _percentEncode(String value) {
  final buffer = StringBuffer();
  for (final byte in utf8.encode(value)) {
    final isUnreserved =
        (byte >= 0x41 && byte <= 0x5A) || // A-Z
        (byte >= 0x61 && byte <= 0x7A) || // a-z
        (byte >= 0x30 && byte <= 0x39) || // 0-9
        byte == 0x2D || // -
        byte == 0x5F || // _
        byte == 0x2E || // .
        byte == 0x7E; // ~
    if (isUnreserved) {
      buffer.writeCharCode(byte);
    } else {
      buffer.write('%${byte.toRadixString(16).toUpperCase().padLeft(2, '0')}');
    }
  }
  return buffer.toString();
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
