import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/subscriptions_config.dart';

const _userChannelIdsKey = 'user_channel_ids';
const _longOnlyKey = 'long_only';

/// 訂閱頻道清單：預設頻道 + 使用者新增（最多 [maxUserChannels] 個，本機持久化）。
class SubscriptionsController extends AsyncNotifier<List<ChannelSubscription>> {
  @override
  Future<List<ChannelSubscription>> build() async {
    final prefs = await SharedPreferences.getInstance();
    final userIds = prefs.getStringList(_userChannelIdsKey) ?? const [];
    return [
      ...seedChannels,
      for (final id in userIds.take(maxUserChannels))
        ChannelSubscription(name: id, channelId: id),
    ];
  }

  /// 使用者已新增的頻道數。
  int get userChannelCount =>
      (state.value ?? const []).where((c) => !c.isSeed).length;

  /// 還可新增的頻道數。
  int get remainingSlots => maxUserChannels - userChannelCount;

  /// 新增頻道。[input] 可為 channel ID 或含有 channel ID 的頻道 URL。
  /// 成功回傳 `null`，失敗回傳錯誤訊息（給 UI 顯示）。
  Future<String?> addChannel(String input) async {
    final channelId = extractChannelId(input);
    if (channelId == null) {
      return '找不到 channel ID。請貼上 UC 開頭的 channel ID，'
          '或 https://www.youtube.com/channel/UC... 形式的頻道網址'
          '（@handle 目前不支援）。';
    }
    final current = state.value ?? const <ChannelSubscription>[];
    if (current.any((c) => c.channelId == channelId)) {
      return '這個頻道已經在訂閱清單裡了。';
    }
    if (remainingSlots <= 0) {
      return '已達上限：最多可自行新增 $maxUserChannels 個頻道'
          '（加上預設頻道共 ${seedChannels.length + maxUserChannels} 個）。'
          '請先刪除一個再新增。';
    }
    final updated = [
      ...current,
      ChannelSubscription(name: channelId, channelId: channelId),
    ];
    state = AsyncData(updated);
    await _persist(updated);
    return null;
  }

  /// 刪除使用者新增的頻道（預設頻道不可刪）。
  Future<void> removeChannel(String channelId) async {
    final current = state.value ?? const <ChannelSubscription>[];
    final updated = current
        .where((c) => c.isSeed || c.channelId != channelId)
        .toList();
    state = AsyncData(updated);
    await _persist(updated);
  }

  Future<void> _persist(List<ChannelSubscription> channels) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(
      _userChannelIdsKey,
      channels.where((c) => !c.isSeed).map((c) => c.channelId).toList(),
    );
  }
}

final subscriptionsProvider =
    AsyncNotifierProvider<SubscriptionsController, List<ChannelSubscription>>(
      SubscriptionsController.new,
    );

/// 是否只看長片（UULF 播放清單，排除 Shorts），本機持久化。
class LongOnlyController extends AsyncNotifier<bool> {
  @override
  Future<bool> build() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_longOnlyKey) ?? false;
  }

  Future<void> setLongOnly(bool value) async {
    state = AsyncData(value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_longOnlyKey, value);
  }
}

final longOnlyProvider = AsyncNotifierProvider<LongOnlyController, bool>(
  LongOnlyController.new,
);
