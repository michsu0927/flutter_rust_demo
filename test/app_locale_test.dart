import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_demo/app.dart';
import 'package:flutter_rust_demo/route/app_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  const expectedLocale = Locale.fromSubtags(
    languageCode: 'zh',
    scriptCode: 'Hant',
    countryCode: 'TW',
  );

  GoRouter buildStubRouter({required WidgetBuilder builder}) {
    return GoRouter(
      initialLocation: '/',
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) => Scaffold(body: Builder(builder: builder)),
        ),
      ],
    );
  }

  testWidgets('resolves Traditional Chinese locale and MaterialLocalizations', (
    tester,
  ) async {
    Locale? resolvedLocale;
    MaterialLocalizations? materialLocalizations;

    final router = buildStubRouter(
      builder: (context) {
        resolvedLocale = Localizations.localeOf(context);
        materialLocalizations = MaterialLocalizations.of(context);
        return const SizedBox.shrink();
      },
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appRouterProvider.overrideWithValue(router)],
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();

    expect(resolvedLocale, expectedLocale);
    expect(materialLocalizations, isNotNull);
    expect(materialLocalizations!.backButtonTooltip, '返回');
    expect(materialLocalizations!.okButtonLabel, '確定');
    expect(materialLocalizations!.cancelButtonLabel, '取消');
    expect(materialLocalizations!.closeButtonTooltip, '關閉');
  });

  testWidgets('overrides English platform locale with Traditional Chinese', (
    tester,
  ) async {
    tester.platformDispatcher.localeTestValue = const Locale('en', 'US');
    addTearDown(tester.platformDispatcher.clearLocaleTestValue);

    Locale? resolvedLocale;
    MaterialLocalizations? materialLocalizations;

    final router = buildStubRouter(
      builder: (context) {
        resolvedLocale = Localizations.localeOf(context);
        materialLocalizations = MaterialLocalizations.of(context);
        return const SizedBox.shrink();
      },
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [appRouterProvider.overrideWithValue(router)],
        child: const App(),
      ),
    );
    await tester.pumpAndSettle();

    expect(resolvedLocale, expectedLocale);
    expect(materialLocalizations?.backButtonTooltip, '返回');
    expect(materialLocalizations?.okButtonLabel, '確定');
  });
}
