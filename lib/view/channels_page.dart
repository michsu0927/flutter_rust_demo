import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../config/subscriptions_config.dart';
import '../controller/subscriptions_controller.dart';
import '../service/youtube_service.dart';
import '../src/rust/api/youtube.dart' show ChannelCandidate;
import '../utils/thumbnail_url.dart';
import 'widgets/accessible_controls.dart';
import 'widgets/accessible_media.dart';
import 'widgets/accessible_status_widgets.dart';

/// 頻道設定頁：預設頻道 + 使用者新增（最多 [maxUserChannels] 個）。
///
/// 新增方式：輸入頻道名稱或 `@handle` 搜尋後點選候選，
/// 或直接貼 channel ID / 頻道網址。
class ChannelsPage extends ConsumerStatefulWidget {
  const ChannelsPage({super.key});

  @override
  ConsumerState<ChannelsPage> createState() => _ChannelsPageState();
}

class _ChannelsPageState extends ConsumerState<ChannelsPage> {
  final _inputController = TextEditingController();
  final _inputFocusNode = FocusNode();

  bool _searching = false;
  List<ChannelCandidate>? _candidates;
  String? _inputError;
  String? _liveErrorAnnouncement;
  String _searchedQuery = '';

  @override
  void dispose() {
    _inputController.dispose();
    _inputFocusNode.dispose();
    super.dispose();
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _setInputError(String message, {bool requestFocus = true}) {
    setState(() {
      _inputError = message;
      _liveErrorAnnouncement = requestFocus ? null : message;
    });
    if (requestFocus) {
      _inputFocusNode.requestFocus();
    }
  }

  /// 輸入是 channel ID / 網址就直接新增；否則當頻道名稱或 @handle 搜尋。
  Future<void> _addOrSearch() async {
    final input = _inputController.text.trim();
    if (input.isEmpty) {
      _setInputError('請輸入頻道名稱、@handle、channel ID 或頻道網址。');
      return;
    }

    if (extractChannelId(input) != null) {
      final error = await ref
          .read(subscriptionsProvider.notifier)
          .addChannel(input);
      if (!mounted) return;
      if (error != null) {
        _setInputError(error);
      } else {
        _inputController.clear();
        setState(() {
          _candidates = null;
          _inputError = null;
          _liveErrorAnnouncement = null;
        });
        _showMessage('已新增頻道');
      }
      return;
    }

    setState(() {
      _searching = true;
      _inputError = null;
      _liveErrorAnnouncement = null;
      _candidates = null;
      _searchedQuery = input;
    });
    try {
      final candidates = await ref
          .read(youtubeServiceProvider)
          .searchChannels(input);
      if (!mounted) return;
      setState(() {
        _candidates = candidates;
        _inputError = null;
        _liveErrorAnnouncement = null;
      });
    } catch (e) {
      if (!mounted) return;
      _setInputError('搜尋失敗：$e\n也可以改貼 channel ID 或頻道網址直接新增。');
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _addCandidate(ChannelCandidate candidate) async {
    final error = await ref
        .read(subscriptionsProvider.notifier)
        .addChannelById(candidate.channelId, name: candidate.title);
    if (!mounted) return;
    if (error != null) {
      _setInputError(error, requestFocus: false);
    } else {
      _inputController.clear();
      setState(() {
        _candidates = null;
        _inputError = null;
        _liveErrorAnnouncement = null;
      });
      _showMessage('已新增頻道：${candidate.title}');
    }
  }

  @override
  Widget build(BuildContext context) {
    final subscriptions = ref.watch(subscriptionsProvider);
    final longOnly = ref.watch(longOnlyProvider);
    final notifier = ref.watch(subscriptionsProvider.notifier);
    final remaining = subscriptions.hasValue ? notifier.remainingSlots : null;
    final subscribedIds = {
      for (final c in subscriptions.value ?? const <ChannelSubscription>[])
        c.channelId,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('頻道設定'),
        leading: LabeledIconButton(
          icon: const Icon(Icons.arrow_back),
          label: '返回影片清單',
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
          _SectionHeading(
            '訂閱頻道',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            remaining == null
                ? '載入中…'
                : '預設 ${seedChannels.length} 個 + 自行新增上限 $maxUserChannels 個，'
                      '還可新增 $remaining 個。',
          ),
          const SizedBox(height: 8),
          subscriptions.when(
            loading: () => const Center(
              child: AccessibleLoadingIndicator(label: '正在載入訂閱頻道'),
            ),
            error: (error, _) => LiveStatusRegion(message: '載入失敗：$error'),
            data: (channels) => Column(
              children: [
                for (final channel in channels)
                  ListTile(
                    leading: DecorativeIcon(
                      channel.isSeed
                          ? Icons.push_pin_outlined
                          : Icons.person_outline,
                    ),
                    title: Text(channel.name),
                    subtitle: Text(channel.channelId),
                    trailing: channel.isSeed
                        ? const Chip(label: Text('預設'))
                        : LabeledIconButton(
                            icon: const Icon(Icons.delete_outline),
                            label: '刪除',
                            semanticLabel: '刪除 ${channel.name}',
                            onPressed: () => ref
                                .read(subscriptionsProvider.notifier)
                                .removeChannel(channel.channelId),
                          ),
                  ),
              ],
            ),
          ),
          const Divider(),
          _SectionHeading(
            '新增頻道',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _inputController,
            focusNode: _inputFocusNode,
            decoration: InputDecoration(
              labelText: '頻道名稱、@handle、Channel ID 或頻道網址',
              hintText: '例如：泛科學、@microsoft、UC...',
              border: const OutlineInputBorder(),
              errorText: _inputError,
              errorMaxLines: 3,
            ),
            onChanged: (_) {
              if (_inputError != null || _liveErrorAnnouncement != null) {
                setState(() {
                  _inputError = null;
                  _liveErrorAnnouncement = null;
                });
              }
            },
            onSubmitted: (_) => _addOrSearch(),
          ),
          if (_liveErrorAnnouncement != null)
            Semantics(
              liveRegion: true,
              label: _liveErrorAnnouncement,
              child: const SizedBox.shrink(),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: ((remaining ?? 0) > 0 && !_searching)
                ? _addOrSearch
                : null,
            icon: _searching
                ? const AccessibleLoadingIndicator(
                    label: '正在搜尋頻道',
                    liveRegion: false,
                    size: 18,
                    strokeWidth: 2,
                  )
                : const DecorativeIcon(Icons.search),
            label: Text(
              _searching
                  ? '搜尋中…'
                  : (remaining ?? 0) > 0
                  ? '搜尋 / 新增（剩 $remaining 個名額）'
                  : '已達新增上限',
            ),
          ),
          if (_searching) ...[
            const SizedBox(height: 12),
            LiveStatusRegion(
              message: '正在搜尋「$_searchedQuery」…',
              style: Theme.of(context).textTheme.bodyMedium,
            ),
          ],
          if (_candidates != null) ...[
            const SizedBox(height: 12),
            if (_candidates!.isEmpty)
              LiveStatusRegion(
                message:
                    '找不到符合「$_searchedQuery」的頻道，請換個關鍵字，'
                    '或貼 channel ID / 頻道網址直接新增。',
              )
            else ...[
              _SectionHeading(
                '搜尋結果（點選加入訂閱）',
                style: Theme.of(context).textTheme.titleSmall,
              ),
              if (_liveErrorAnnouncement == null)
                LiveStatusRegion(
                  message: '找到 ${_candidates!.length} 個搜尋結果',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              const SizedBox(height: 4),
              for (final candidate in _candidates!)
                _CandidateTile(
                  candidate: candidate,
                  alreadySubscribed: subscribedIds.contains(
                    candidate.channelId,
                  ),
                  onTap: () => _addCandidate(candidate),
                ),
            ],
          ],
          const SizedBox(height: 16),
          const Text(
            '輸入頻道名稱或 @handle 會到 YouTube 搜尋並列出候選頻道，'
            '點選後自動加入其 Atom feed，不需要 Google API / API key。'
            '也可以直接貼 UC 開頭的 channel ID 或 youtube.com/channel/UC... 網址。',
          ),
        ],
      ),
    );
  }
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading(this.text, {this.style});

  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return Semantics(header: true, child: Text(text, style: style));
  }
}

class _CandidateTile extends StatelessWidget {
  const _CandidateTile({
    required this.candidate,
    required this.alreadySubscribed,
    required this.onTap,
  });

  final ChannelCandidate candidate;
  final bool alreadySubscribed;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final subtitleParts = [
      if (candidate.handle.isNotEmpty) candidate.handle,
      if (candidate.subscriberText.isNotEmpty) candidate.subscriberText,
      if (candidate.description.isNotEmpty) candidate.description,
    ];
    final hasSafeThumbnail = isSafeThumbnailUrl(candidate.thumbnailUrl);
    return SemanticActionTile(
      leading: DecorativeAvatar(
        imageUrl: hasSafeThumbnail ? candidate.thumbnailUrl.trim() : '',
        fallbackIcon: Icons.smart_display_outlined,
      ),
      title: Text(candidate.title),
      subtitle: subtitleParts.isEmpty
          ? null
          : Text(
              subtitleParts.join(' · '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
      trailing: alreadySubscribed
          ? const Chip(label: Text('已訂閱'))
          : const DecorativeIcon(Icons.add_circle_outline),
      actionLabel: alreadySubscribed ? null : '加入訂閱：${candidate.title}',
      excludeLeadingSemantics: false,
      excludeTrailingSemantics: false,
      onTap: alreadySubscribed ? null : onTap,
    );
  }
}
