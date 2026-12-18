import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../view/channels_page.dart';
import '../view/video_list_page.dart';

/// go_router 設定：影片清單（/）與頻道設定（/channels）。
final appRouterProvider = Provider<GoRouter>(
  (ref) => GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(path: '/', builder: (_, _) => const VideoListPage()),
      GoRoute(path: '/channels', builder: (_, _) => const ChannelsPage()),
    ],
  ),
);
