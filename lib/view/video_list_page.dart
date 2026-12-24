import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../controller/video_list_controller.dart';
import '../src/rust/api/youtube.dart';
import '../utils/thumbnail_url.dart';
import 'widgets/accessible_controls.dart';
import 'widgets/accessible_media.dart';

/// 影片清單頁：純 UI，只做 ref.watch / ref.read。
class VideoListPage extends ConsumerStatefulWidget {
  const VideoListPage({super.key});

  @override
  ConsumerState<VideoListPage> createState() => _VideoListPageState();
}

class _VideoListPageState extends ConsumerState<VideoListPage> {
  final _searchController = TextEditingController();

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final videos = ref.watch(videoListProvider);

    return Scaffold(
      appBar: AppBar(
        title: const Text('YouTube 訂閱'),
        actions: [
          LabeledIconButton(
            icon: const Icon(Icons.refresh),
            label: '重新整理',
            onPressed: () => ref.read(videoListProvider.notifier).refresh(),
          ),
          LabeledIconButton(
            icon: const Icon(Icons.subscriptions_outlined),
            label: '頻道設定',
            onPressed: () => context.go('/channels'),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: SearchBar(
              controller: _searchController,
              hintText: '搜尋標題 / 頻道 / 簡介',
              leading: const DecorativeIcon(Icons.search),
              trailing: [
                if (_searchController.text.isNotEmpty)
                  LabeledIconButton(
                    icon: const Icon(Icons.clear),
                    label: '清除搜尋',
                    onPressed: () {
                      _searchController.clear();
                      ref.read(videoListProvider.notifier).setKeyword('');
                      setState(() {});
                    },
                  ),
              ],
              onSubmitted: (value) {
                ref.read(videoListProvider.notifier).setKeyword(value);
                setState(() {});
              },
            ),
          ),
          Expanded(
            child: videos.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (error, _) => _ErrorView(
                message: '$error',
                onRetry: () => ref.read(videoListProvider.notifier).refresh(),
              ),
              data: (list) {
                if (list.isEmpty) {
                  return const Center(
                    child: Text('沒有影片。試著清除搜尋關鍵字，或到頻道設定新增頻道。'),
                  );
                }
                return RefreshIndicator(
                  onRefresh: () =>
                      ref.read(videoListProvider.notifier).refresh(),
                  child: ListView.separated(
                    itemCount: list.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) =>
                        _VideoTile(video: list[index]),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _VideoTile extends StatelessWidget {
  const _VideoTile({required this.video});

  final Video video;

  @override
  Widget build(BuildContext context) {
    final date = video.published.length >= 10
        ? video.published.substring(0, 10)
        : video.published;
    final views = video.viewCount;
    final hasSafeThumbnail = isSafeThumbnailUrl(video.thumbnailUrl);
    return MergeSemantics(
      child: ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        leading: ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: hasSafeThumbnail
              ? DecorativeNetworkImage(
                  url: video.thumbnailUrl.trim(),
                  width: 128,
                  height: 72,
                  fit: BoxFit.cover,
                  fallbackIcon: Icons.ondemand_video_outlined,
                )
              : const SizedBox(
                  width: 128,
                  height: 72,
                  child: DecorativeIcon(Icons.ondemand_video_outlined),
                ),
        ),
        title: Text(video.title, maxLines: 2, overflow: TextOverflow.ellipsis),
        subtitle: Text(
          [
            video.channelName,
            date,
            if (views != null) '觀看 ${_formatCount(views)}',
          ].join(' · '),
        ),
        onTap: () => _openExternally(context, video.url),
      ),
    );
  }

  Future<void> _openExternally(BuildContext context, String url) async {
    final uri = parseValidYouTubeWatchUri(url);
    if (uri == null) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('無法開啟連結：$url')));
      }
      return;
    }
    final ok = await launchUrl(
      uri,
      mode: LaunchMode.externalApplication,
    );
    if (!ok && context.mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('無法開啟連結：$url')));
    }
  }
}

final RegExp _youtubeVideoIdPattern = RegExp(r'^[A-Za-z0-9_-]{11}$');

/// 驗證外部開啟的 YouTube 影片網址，僅允許標準 `https://www.youtube.com/watch?v=<11字元ID>`。
Uri? parseValidYouTubeWatchUri(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null ||
      uri.scheme != 'https' ||
      uri.host != 'www.youtube.com' ||
      uri.userInfo.isNotEmpty ||
      uri.hasPort ||
      uri.path != '/watch' ||
      uri.hasFragment ||
      uri.fragment.isNotEmpty) {
    return null;
  }
  final params = uri.queryParametersAll;
  if (params.length != 1) return null;
  final videoIds = params['v'];
  if (videoIds == null || videoIds.length != 1) return null;
  final videoId = videoIds.single;
  if (!_youtubeVideoIdPattern.hasMatch(videoId)) return null;
  if (uri.query != 'v=$videoId') return null;
  return uri;
}

String _formatCount(Object count) {
  final value = int.tryParse('$count') ?? 0;
  if (value >= 10000) return '${(value / 10000).toStringAsFixed(1)} 萬';
  return '$value';
}

class _ErrorView extends StatelessWidget {
  const _ErrorView({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const DecorativeIcon(Icons.cloud_off_outlined, size: 48),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            FilledButton(onPressed: onRetry, child: const Text('重試')),
          ],
        ),
      ),
    );
  }
}
