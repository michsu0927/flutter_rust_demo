import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_demo/service/youtube_service.dart';
import 'package:flutter_rust_demo/src/rust/api/youtube.dart'
    show ChannelCandidate;
import 'package:flutter_rust_demo/view/channels_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeYoutubeService extends YoutubeService {
  const _FakeYoutubeService(this.candidates);

  final List<ChannelCandidate> candidates;

  @override
  Future<List<ChannelCandidate>> searchChannels(String query) async {
    return candidates;
  }
}

const _sampleCandidate = ChannelCandidate(
  channelId: 'UC1234567890123456789012',
  title: '測試頻道',
  handle: '@testchannel',
  description: '測試用頻道說明',
  thumbnailUrl: '',
  subscriberText: '1萬位訂閱者',
);

Widget _buildTestApp({required YoutubeService youtubeService}) {
  return ProviderScope(
    overrides: [youtubeServiceProvider.overrideWithValue(youtubeService)],
    child: const MaterialApp(home: ChannelsPage()),
  );
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ChannelsPage semantic headers', () {
    testWidgets('exposes static section titles as semantic headers', (
      tester,
    ) async {
      final semantics = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          _buildTestApp(youtubeService: const _FakeYoutubeService([])),
        );
        await tester.pumpAndSettle();

        final subscriptionsHeading = find.text('訂閱頻道');
        final addChannelHeading = find.text('新增頻道');
        final searchResultsHeading = find.text('搜尋結果（點選加入訂閱）');

        expect(subscriptionsHeading, findsOneWidget);
        expect(addChannelHeading, findsOneWidget);
        expect(searchResultsHeading, findsNothing);

        expect(
          tester.getSemantics(subscriptionsHeading),
          matchesSemantics(label: '訂閱頻道', isHeader: true),
        );
        expect(
          tester.getSemantics(addChannelHeading),
          matchesSemantics(label: '新增頻道', isHeader: true),
        );

        final context = tester.element(subscriptionsHeading);
        final expectedStyle = Theme.of(context).textTheme.titleMedium;
        expect(tester.widget<Text>(subscriptionsHeading).style, expectedStyle);
        expect(tester.widget<Text>(addChannelHeading).style, expectedStyle);
      } finally {
        semantics.dispose();
      }
    });

    testWidgets(
      'exposes search results title as semantic header when candidates load '
      'and removes it when candidates clear',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _buildTestApp(
              youtubeService: const _FakeYoutubeService([_sampleCandidate]),
            ),
          );
          await tester.pumpAndSettle();

          expect(find.text('搜尋結果（點選加入訂閱）'), findsNothing);

          await tester.enterText(find.byType(TextField), '測試');
          await tester.tap(find.byIcon(Icons.search));
          await tester.pumpAndSettle();

          final listScrollable = find
              .descendant(
                of: find.byType(ListView),
                matching: find.byType(Scrollable),
              )
              .first;
          final searchResultsHeading = find.text('搜尋結果（點選加入訂閱）');
          await tester.scrollUntilVisible(
            searchResultsHeading,
            100,
            scrollable: listScrollable,
          );
          await tester.pumpAndSettle();

          expect(searchResultsHeading, findsOneWidget);
          expect(
            tester.getSemantics(searchResultsHeading),
            matchesSemantics(label: '搜尋結果（點選加入訂閱）', isHeader: true),
          );

          final context = tester.element(searchResultsHeading);
          expect(
            tester.widget<Text>(searchResultsHeading).style,
            Theme.of(context).textTheme.titleSmall,
          );

          // Selecting the candidate subscribes and clears _candidates.
          final candidateTile = find.text(_sampleCandidate.title);
          await tester.scrollUntilVisible(
            candidateTile,
            100,
            scrollable: listScrollable,
          );
          await tester.tap(candidateTile);
          await tester.pumpAndSettle();

          expect(find.text('搜尋結果（點選加入訂閱）'), findsNothing);
        } finally {
          semantics.dispose();
        }
      },
    );

    testWidgets(
      'does not render search results header when search returns no candidates',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            _buildTestApp(youtubeService: const _FakeYoutubeService([])),
          );
          await tester.pumpAndSettle();

          await tester.enterText(find.byType(TextField), '不存在的頻道');
          await tester.tap(find.byIcon(Icons.search));
          await tester.pumpAndSettle();

          expect(find.text('搜尋結果（點選加入訂閱）'), findsNothing);
        } finally {
          semantics.dispose();
        }
      },
    );
  });
}
