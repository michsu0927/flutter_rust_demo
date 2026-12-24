import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../config/subscriptions_config.dart';

const _userChannelIdsKey = 'user_channel_ids';
const _userChannelsKey = 'user_channels_v2';
const _longOnlyKey = 'long_only';

/// 訂閱頻道清單：預設頻道 + 使用者新增（最多 [maxUserChannels] 個，本機持久化）。
class SubscriptionsController extends AsyncNotifier<List<ChannelSubscription>> {
  @override
  Future<List<ChannelSubscription>> build() async {
    final prefs = await SharedPreferences.getInstance();
    return [...seedChannels, ..._readUserChannels(prefs)];
  }

  /// 讀取使用者新增的頻道（v2 含名稱；相容 v1 只存 ID 的舊格式）。
  List<ChannelSubscription> _readUserChannels(SharedPreferences prefs) {
    final raw = prefs.getString(_userChannelsKey);
    if (raw != null) {
      try {
        final decoded = jsonDecode(raw) as List<dynamic>;
        final channels = <ChannelSubscription>[];
        for (final entry in decoded) {
          if (channels.length >= maxUserChannels) break;
          if (entry is! Map<String, dynamic> || entry['channelId'] is! String) {
            continue;
          }
          final channelId = (entry['channelId'] as String).trim();
          if (!isValidChannelId(channelId)) continue;
          final rawName = (entry['name'] as String?)?.trim();
          channels.add(
            ChannelSubscription(
              name: (rawName != null && rawName.isNotEmpty)
                  ? rawName
                  : channelId,
              channelId: channelId,
            ),
          );
        }
        return channels;
      } catch (_) {
        // 損壞的本機資料就當作沒有使用者頻道，不讓 App 開不起來。
        return const [];
      }
    }
    final userIds = prefs.getStringList(_userChannelIdsKey) ?? const [];
    final channels = <ChannelSubscription>[];
    for (final rawId in userIds) {
      if (channels.length >= maxUserChannels) break;
      final id = rawId.trim();
      if (!isValidChannelId(id)) continue;
      channels.add(ChannelSubscription(name: id, channelId: id));
    }
    return channels;
  }

  /// 使用者已新增的頻道數。
  int get userChannelCount =>
      (state.value ?? const []).where((c) => !c.isSeed).length;

  /// 還可新增的頻道數。
  int get remainingSlots => maxUserChannels - userChannelCount;

  /// 新增頻道。[input] 可為 channel ID 或含有 channel ID 的頻道 URL。
  /// 成功回傳 `null`，失敗回傳錯誤訊息（給 UI 顯示）。
  /// 頻道名稱 / `@handle` 請先經搜尋取得候選，再呼叫 [addChannelById]。
  Future<String?> addChannel(String input) async {
    final channelId = extractChannelId(input);
    if (channelId == null) {
      return '找不到 channel ID。請輸入頻道名稱或 @handle 搜尋，'
          '或貼上 UC 開頭的 channel ID / 頻道網址。';
    }
    return addChannelById(channelId);
  }

  /// 以已知 channel ID 新增（直接輸入或搜尋候選點選都走這裡）。
  /// [name] 為顯示名稱（搜尋候選的頻道名），未給時先用 channel ID 顯示。
  Future<String?> addChannelById(String channelId, {String? name}) async {
    final normalizedId = channelId.trim();
    if (!isValidChannelId(normalizedId)) {
      return '無效的 channel ID。請使用 UC 開頭、共 24 碼的頻道 ID。';
    }
    final current = state.value ?? const <ChannelSubscription>[];
    if (current.any((c) => c.channelId == normalizedId)) {
      return '這個頻道已經在訂閱清單裡了。';
    }
    if (remainingSlots <= 0) {
      return '已達上限：最多可自行新增 $maxUserChannels 個頻道'
          '（加上預設頻道共 ${seedChannels.length + maxUserChannels} 個）。'
          '請先刪除一個再新增。';
    }
    final displayName = name?.trim();
    final updated = [
      ...current,
      ChannelSubscription(
        name: (displayName == null || displayName.isEmpty)
            ? normalizedId
            : displayName,
        channelId: normalizedId,
      ),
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
    final userChannels = channels.where((c) => !c.isSeed).toList();
    await prefs.setString(
      _userChannelsKey,
      jsonEncode([
        for (final c in userChannels)
          {'name': c.name, 'channelId': c.channelId},
      ]),
    );
    // 同步寫舊格式 ID 清單，讓降版時也讀得到。
    await prefs.setStringList(
      _userChannelIdsKey,
      userChannels.map((c) => c.channelId).toList(),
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
