import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_demo/config/subscriptions_config.dart';
import 'package:flutter_rust_demo/service/youtube_service.dart';
import 'package:flutter_rust_demo/src/rust/api/youtube.dart'
    show ChannelCandidate;
import 'package:flutter_rust_demo/view/channels_page.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeYoutubeService extends YoutubeService {
  const _FakeYoutubeService({this.candidates = const [], this.searchException});

  final List<ChannelCandidate> candidates;
  final Object? searchException;

  @override
  Future<List<ChannelCandidate>> searchChannels(String query) async {
    if (searchException != null) {
      throw searchException!;
    }
    return candidates;
  }
}

Future<void> _pumpChannelsPage(
  WidgetTester tester, {
  YoutubeService youtubeService = const _FakeYoutubeService(),
  Map<String, Object> initialPrefs = const {},
}) async {
  SharedPreferences.setMockInitialValues(initialPrefs);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [youtubeServiceProvider.overrideWithValue(youtubeService)],
      child: const MaterialApp(home: ChannelsPage()),
    ),
  );
  await tester.pumpAndSettle();
}

TextField _findChannelTextField(WidgetTester tester) =>
    tester.widget<TextField>(find.byType(TextField));

Future<void> _scrollToSubmitButton(WidgetTester tester) async {
  await tester.scrollUntilVisible(
    find.byIcon(Icons.search),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'empty submit binds error to TextField errorText without SnackBar',
    (tester) async {
      await _pumpChannelsPage(tester);
      await _scrollToSubmitButton(tester);

      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();

      final textField = _findChannelTextField(tester);
      expect(
        textField.decoration?.errorText,
        '請輸入頻道名稱、@handle、channel ID 或頻道網址。',
      );
      expect(textField.decoration?.errorMaxLines, 3);
      expect(textField.focusNode?.hasFocus, isTrue);
      expect(find.byType(SnackBar), findsNothing);

      // Editing the field clears the inline error.
      await tester.enterText(find.byType(TextField), 'a');
      await tester.pumpAndSettle();
      expect(_findChannelTextField(tester).decoration?.errorText, isNull);
    },
  );

  testWidgets(
    'duplicate channel ID binds error to TextField errorText without SnackBar',
    (tester) async {
      await _pumpChannelsPage(tester);
      await _scrollToSubmitButton(tester);

      await tester.enterText(
        find.byType(TextField),
        seedChannels.first.channelId,
      );
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();

      final textField = _findChannelTextField(tester);
      expect(textField.decoration?.errorText, '這個頻道已經在訂閱清單裡了。');
      expect(textField.focusNode?.hasFocus, isTrue);
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  testWidgets(
    'channel limit error binds to TextField errorText without SnackBar',
    (tester) async {
      final fiveUserChannels = [
        for (var i = 0; i < maxUserChannels; i++)
          {'name': 'User Channel $i', 'channelId': 'UC${'A' * 21}$i'},
      ];
      await _pumpChannelsPage(
        tester,
        initialPrefs: {'user_channels_v2': jsonEncode(fiveUserChannels)},
      );
      await _scrollToSubmitButton(tester);

      await tester.enterText(
        find.byType(TextField),
        'UC1234567890123456789012',
      );
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      final textField = _findChannelTextField(tester);
      expect(
        textField.decoration?.errorText,
        contains('已達上限：最多可自行新增 $maxUserChannels 個頻道'),
      );
      expect(textField.focusNode?.hasFocus, isTrue);
      expect(find.byType(SnackBar), findsNothing);
    },
  );

  testWidgets(
    'search error binds to TextField errorText with fallback hint and clears on edit',
    (tester) async {
      await _pumpChannelsPage(
        tester,
        youtubeService: const _FakeYoutubeService(
          searchException: YoutubeServiceException('network timeout'),
        ),
      );
      await _scrollToSubmitButton(tester);

      await tester.enterText(find.byType(TextField), 'PanSci');
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();

      final textField = _findChannelTextField(tester);
      expect(
        textField.decoration?.errorText,
        allOf(
          contains('搜尋失敗：network timeout'),
          contains('也可以改貼 channel ID 或頻道網址直接新增。'),
        ),
      );
      expect(textField.focusNode?.hasFocus, isTrue);
      expect(find.byType(SnackBar), findsNothing);
      // No detached fallback Text widget outside TextField InputDecoration.
      expect(find.text('也可以改貼 channel ID 或頻道網址直接新增。'), findsNothing);

      // Editing clears the search error.
      await tester.enterText(find.byType(TextField), 'PanSci 2');
      await tester.pumpAndSettle();
      expect(_findChannelTextField(tester).decoration?.errorText, isNull);
    },
  );

  testWidgets(
    'candidate add error binds to TextField errorText without SnackBar or stealing focus',
    (tester) async {
      // 4 user channels so 1 slot remains; search returns 2 candidates.
      final fourUserChannels = [
        for (var i = 0; i < maxUserChannels - 1; i++)
          {'name': 'User Channel $i', 'channelId': 'UC${'B' * 21}$i'},
      ];
      const candidates = [
        ChannelCandidate(
          channelId: 'UC1111111111111111111111',
          title: 'First Candidate',
          handle: '@first',
          description: 'First desc',
          thumbnailUrl: '',
          subscriberText: '1K',
        ),
        ChannelCandidate(
          channelId: 'UC2222222222222222222222',
          title: 'Second Candidate',
          handle: '@second',
          description: 'Second desc',
          thumbnailUrl: '',
          subscriberText: '2K',
        ),
      ];

      await _pumpChannelsPage(
        tester,
        youtubeService: const _FakeYoutubeService(candidates: candidates),
        initialPrefs: {'user_channels_v2': jsonEncode(fourUserChannels)},
      );
      await _scrollToSubmitButton(tester);

      // Search for candidates.
      await tester.enterText(find.byType(TextField), 'Candidate');
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();

      expect(find.text('First Candidate'), findsOneWidget);
      expect(_findChannelTextField(tester).decoration?.errorText, isNull);

      // Unfocus the TextField to simulate browsing candidate tiles.
      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      // Add First Candidate (succeeds and uses the last slot).
      await tester.scrollUntilVisible(
        find.text('First Candidate'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('First Candidate'));
      await tester.pumpAndSettle();
      expect(find.text('已新增頻道：First Candidate'), findsOneWidget);

      // Dismiss SnackBar, then re-search via keyboard submit to get candidates
      // while at limit (0 remaining slots), and tap Second Candidate.
      ScaffoldMessenger.of(tester.element(find.byType(ChannelsPage)))
          .hideCurrentSnackBar();
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField), 'Candidate');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      FocusManager.instance.primaryFocus?.unfocus();
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('Second Candidate'),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Second Candidate'));
      await tester.pumpAndSettle();

      final textField = _findChannelTextField(tester);
      expect(
        textField.decoration?.errorText,
        contains('已達上限：最多可自行新增 $maxUserChannels 個頻道'),
      );
      expect(textField.focusNode?.hasFocus, isFalse);
      expect(find.byType(SnackBar), findsNothing);
      final liveRegionFinder = find.byWidgetPredicate(
        (widget) => widget is Semantics && widget.properties.liveRegion == true,
      );
      expect(liveRegionFinder, findsOneWidget);
      final liveRegionSemantics = tester.widget<Semantics>(liveRegionFinder);
      expect(
        liveRegionSemantics.properties.label,
        contains('已達上限：最多可自行新增 $maxUserChannels 個頻道'),
      );
    },
  );

  testWidgets(
    'successful channel ID add clears prior error and shows SnackBar',
    (tester) async {
      await _pumpChannelsPage(tester);
      await _scrollToSubmitButton(tester);

      // Trigger empty error first.
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();
      expect(_findChannelTextField(tester).decoration?.errorText, isNotNull);

      // Submit a valid new channel ID.
      await tester.enterText(
        find.byType(TextField),
        'UC9999999999999999999999',
      );
      await tester.tap(find.byIcon(Icons.search));
      await tester.pumpAndSettle();

      expect(_findChannelTextField(tester).decoration?.errorText, isNull);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('已新增頻道'), findsOneWidget);
    },
  );
}
