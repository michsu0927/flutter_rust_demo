import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'route/app_router.dart';

class App extends ConsumerWidget {
  const App({super.key});

  static const _traditionalChineseLocale = Locale.fromSubtags(
    languageCode: 'zh',
    scriptCode: 'Hant',
    countryCode: 'TW',
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return MaterialApp.router(
      title: 'YouTube 訂閱',
      locale: _traditionalChineseLocale,
      supportedLocales: const [_traditionalChineseLocale, Locale('zh', 'TW')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFFFF0000)),
      ),
      routerConfig: ref.watch(appRouterProvider),
    );
  }
}
