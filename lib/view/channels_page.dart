import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../config/subscriptions_config.dart';
import '../controller/subscriptions_controller.dart';

/// 頻道設定頁：預設頻道 + 使用者新增（最多 [maxUserChannels] 個）。
class ChannelsPage extends ConsumerStatefulWidget {
  const ChannelsPage({super.key});

  @override
  ConsumerState<ChannelsPage> createState() => _ChannelsPageState();
}

class _ChannelsPageState extends ConsumerState<ChannelsPage> {
  final _inputController = TextEditingController();

  @override
  void dispose() {
    _inputController.dispose();
    super.dispose();
  }

  Future<void> _add() async {
    final error = await ref
        .read(subscriptionsProvider.notifier)
        .addChannel(_inputController.text);
    if (!mounted) return;
    if (error != null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error)));
    } else {
      _inputController.clear();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已新增頻道')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final subscriptions = ref.watch(subscriptionsProvider);
    final longOnly = ref.watch(longOnlyProvider);
    final notifier = ref.watch(subscriptionsProvider.notifier);
    final remaining = subscriptions.hasValue ? notifier.remainingSlots : null;

    return Scaffold(
      appBar: AppBar(
        title: const Text('頻道設定'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/'),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          SwitchListTile(
            title: const Text('只看長片（排除 Shorts）'),
            subtitle: const Text('使用 UULF 播放清單 feed'),
            value: longOnly.value ?? false,
            onChanged: (value) =>
                ref.read(longOnlyProvider.notifier).setLongOnly(value),
          ),
          const Divider(),
          Text('訂閱頻道', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            remaining == null
                ? '載入中…'
                : '預設 ${seedChannels.length} 個 + 自行新增上限 $maxUserChannels 個，'
                      '還可新增 $remaining 個。',
          ),
          const SizedBox(height: 8),
          subscriptions.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Text('載入失敗：$error'),
            data: (channels) => Column(
              children: [
                for (final channel in channels)
                  ListTile(
                    leading: Icon(
                      channel.isSeed
                          ? Icons.push_pin_outlined
                          : Icons.person_outline,
                    ),
                    title: Text(channel.name),
                    subtitle: Text(channel.channelId),
                    trailing: channel.isSeed
                        ? const Chip(label: Text('預設'))
                        : IconButton(
                            icon: const Icon(Icons.delete_outline),
                            tooltip: '刪除',
                            onPressed: () => ref
                                .read(subscriptionsProvider.notifier)
                                .removeChannel(channel.channelId),
                          ),
                  ),
              ],
            ),
          ),
          const Divider(),
          Text('新增頻道', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          TextField(
            controller: _inputController,
            decoration: const InputDecoration(
              labelText: 'Channel ID 或頻道網址',
              hintText: 'UC... 或 https://www.youtube.com/channel/UC...',
              border: OutlineInputBorder(),
            ),
            onSubmitted: (_) => _add(),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: (remaining ?? 0) > 0 ? _add : null,
            icon: const Icon(Icons.add),
            label: Text(
              (remaining ?? 0) > 0 ? '新增（剩 $remaining 個名額）' : '已達新增上限',
            ),
          ),
          const SizedBox(height: 16),
          const Text(
            '如何取得 Channel ID：在電腦瀏覽器開啟頻道頁，網址列若是 '
            'youtube.com/channel/UC...，UC 開頭那串就是；'
            '若是 @handle 形式，可在頻道「關於」頁的分享連結中查看，'
            '或檢視頁面原始碼搜尋 "channelId"。'
            '本 App v1 不支援直接輸入 @handle。',
          ),
        ],
      ),
    );
  }
}
