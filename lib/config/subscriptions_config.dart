/// 訂閱頻道設定。
///
/// 預設頻道由使用者選定；使用者可在 App 內再新增最多 [maxUserChannels] 個，
/// 新增的清單存在本機（shared_preferences），不會寫回這裡。
library;

/// 使用者可自行新增的頻道上限（不含預設頻道）。
const int maxUserChannels = 5;

class ChannelSubscription {
  const ChannelSubscription({
    required this.name,
    required this.channelId,
    this.isSeed = false,
  });

  /// 顯示名稱。搜尋新增時為頻道名；直接貼 ID 時先用 channel ID 顯示。
  final String name;
  final String channelId;

  /// 是否為預設頻道（不可在 App 內刪除）。
  final bool isSeed;
}

/// 預設訂閱頻道（使用者選定，2026-12-18）。
const List<ChannelSubscription> seedChannels = [
  ChannelSubscription(
    name: 'PanSci 泛科學',
    channelId: 'UCuHHKbwC0TWjeqxbqdO-N_g',
    isSeed: true,
  ),
  ChannelSubscription(
    name: 'Microsoft',
    channelId: 'UCFtEEv80fQVKkD4h1PF-Xqw',
    isSeed: true,
  ),
];

final RegExp _channelIdPattern = RegExp(r'UC[A-Za-z0-9_-]{22}');

/// 從使用者輸入（channel ID 或頻道 URL）擷取 channel ID。
///
/// 支援 `UC...` 本身，以及含有 `UC...` 的 URL，
/// 例如 `https://www.youtube.com/channel/UC...`。
/// `@handle` / 頻道名稱無法直接換算，回傳 `null`，
/// 由搜尋流程（Rust `search_channels`）解析成候選頻道。
String? extractChannelId(String input) {
  final match = _channelIdPattern.firstMatch(input.trim());
  return match?.group(0);
}

bool isValidChannelId(String input) => extractChannelId(input) == input.trim();
