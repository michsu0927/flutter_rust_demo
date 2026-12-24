import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_demo/service/youtube_service.dart';
import 'package:flutter_rust_demo/src/rust/api/youtube.dart';
import 'package:flutter_rust_demo/view/channels_page.dart';
import 'package:flutter_rust_demo/view/video_list_page.dart';
import 'package:flutter_rust_demo/view/widgets/accessible_controls.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeYoutubeService extends YoutubeService {
  const _FakeYoutubeService({this.candidates = const []});

  final List<ChannelCandidate> candidates;

  @override
  Future<List<Video>> fetchChannelVideos({
    required List<String> channelIds,
    required bool longOnly,
  }) async => const [];

  @override
  Future<List<Video>> filterVideos(List<Video> videos, String keyword) async {
    final q = keyword.trim().toLowerCase();
    if (q.isEmpty) return videos;
    return videos
        .where(
          (v) =>
              v.title.toLowerCase().contains(q) ||
              v.channelName.toLowerCase().contains(q) ||
              v.description.toLowerCase().contains(q),
        )
        .toList();
  }

  @override
  Future<List<ChannelCandidate>> searchChannels(String query) async =>
      candidates;
}

void main() {
  group('LabeledIconButton', () {
    test('asserts non-empty label in debug mode', () {
      expect(
        () => LabeledIconButton(
          icon: const Icon(Icons.clear),
          label: '   ',
          onPressed: () {},
        ),
        throwsAssertionError,
      );
    });

    test('asserts non-empty semanticLabel when provided', () {
      expect(
        () => LabeledIconButton(
          icon: const Icon(Icons.delete_outline),
          label: '刪除',
          semanticLabel: '  ',
          onPressed: () {},
        ),
        throwsAssertionError,
      );
    });

    testWidgets('exposes label and button role when semanticLabel is omitted', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: LabeledIconButton(
                icon: const Icon(Icons.refresh),
                label: '重新整理',
                onPressed: () {},
              ),
            ),
          ),
        );

        final node = tester.getSemantics(find.byType(LabeledIconButton));
        expect(
          node,
          matchesSemantics(
            tooltip: '重新整理',
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
            hasFocusAction: true,
            isFocusable: true,
          ),
        );
      } finally {
        handle.dispose();
      }
    });

    testWidgets(
      'suppresses duplicate tooltip semantics when semanticLabel differs',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: LabeledIconButton(
                  icon: const Icon(Icons.delete_outline),
                  label: '刪除',
                  semanticLabel: '刪除 測試頻道',
                  onPressed: () {},
                ),
              ),
            ),
          );

          final tooltip = tester.widget<Tooltip>(find.byType(Tooltip));
          expect(tooltip.message, '刪除');
          expect(tooltip.excludeFromSemantics, isTrue);

          final node = tester.getSemantics(find.byType(LabeledIconButton));
          expect(
            node,
            matchesSemantics(
              label: '刪除 測試頻道',
              tooltip: '',
              isButton: true,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true,
              hasFocusAction: true,
              isFocusable: true,
            ),
          );
        } finally {
          handle.dispose();
        }
      },
    );
  });

  group('SemanticActionTile', () {
    testWidgets(
      'exposes actionLabel when enabled and excludes decorative icons',
      (tester) async {
        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: SemanticActionTile(
                  leading: const Icon(Icons.smart_display_outlined),
                  title: const Text('測試頻道'),
                  subtitle: const Text('@test'),
                  trailing: const Icon(Icons.add_circle_outline),
                  actionLabel: '加入訂閱：測試頻道',
                  onTap: () {},
                ),
              ),
            ),
          );

          final node = tester.getSemantics(find.byType(SemanticActionTile));
          expect(
            node,
            matchesSemantics(
              label: '加入訂閱：測試頻道\n測試頻道\n@test',
              isButton: true,
              hasEnabledState: true,
              isEnabled: true,
              hasSelectedState: true,
              hasTapAction: true,
              hasFocusAction: true,
              isFocusable: true,
            ),
          );

          final excludeAncestors = find.ancestor(
            of: find.byIcon(Icons.add_circle_outline),
            matching: find.byType(ExcludeSemantics),
          );
          expect(excludeAncestors, findsWidgets);
        } finally {
          handle.dispose();
        }
      },
    );
  });

  group('VideoListPage semantics', () {
    testWidgets('exposes accessible names and roles for all icon buttons', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({});
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              youtubeServiceProvider.overrideWithValue(
                const _FakeYoutubeService(),
              ),
            ],
            child: const MaterialApp(home: VideoListPage()),
          ),
        );
        await tester.pumpAndSettle();

        final refreshButton = find.ancestor(
          of: find.byIcon(Icons.refresh),
          matching: find.byType(LabeledIconButton),
        );
        expect(
          tester.getSemantics(refreshButton),
          matchesSemantics(
            tooltip: '重新整理',
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
            hasFocusAction: true,
            isFocusable: true,
          ),
        );

        final settingsButton = find.ancestor(
          of: find.byIcon(Icons.subscriptions_outlined),
          matching: find.byType(LabeledIconButton),
        );
        expect(
          tester.getSemantics(settingsButton),
          matchesSemantics(
            tooltip: '頻道設定',
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
            hasFocusAction: true,
            isFocusable: true,
          ),
        );

        // Enter text and submit to reveal the trailing clear button in SearchBar.
        await tester.enterText(find.byType(SearchBar), 'Flutter');
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pumpAndSettle();

        final clearButton = find.ancestor(
          of: find.byIcon(Icons.clear),
          matching: find.byType(LabeledIconButton),
        );
        expect(clearButton, findsOneWidget);
        expect(
          tester.getSemantics(clearButton),
          matchesSemantics(
            tooltip: '清除搜尋',
            isButton: true,
            hasEnabledState: true,
            isEnabled: true,
            hasTapAction: true,
            hasFocusAction: true,
            isFocusable: true,
          ),
        );
      } finally {
        handle.dispose();
      }
    });
  });

  group('ChannelsPage semantics', () {
    testWidgets(
      'exposes back button, channel-specific delete labels, and candidate tile actions',
      (tester) async {
        SharedPreferences.setMockInitialValues({
          'user_channels_v2': jsonEncode([
            {'name': 'Rust 官方頻道', 'channelId': 'UCaYhcUwRBNscFNUKTjgPFiA'},
            {'name': 'Flutter 官方', 'channelId': 'UCwXdFgeE9KYzlDdR7TG9cMw'},
          ]),
        });

        const fakeService = _FakeYoutubeService(
          candidates: [
            ChannelCandidate(
              channelId: 'UCnewChannel123456789012',
              title: '新科學頻道',
              handle: '@NewSci',
              description: '科普影片',
              thumbnailUrl: '',
              subscriberText: '10萬位訂閱者',
            ),
            ChannelCandidate(
              channelId: 'UCaYhcUwRBNscFNUKTjgPFiA',
              title: 'Rust 官方頻道',
              handle: '@RustLang',
              description: 'Rust 語言',
              thumbnailUrl: '',
              subscriberText: '5萬位訂閱者',
            ),
          ],
        );

        final handle = tester.ensureSemantics();
        try {
          await tester.pumpWidget(
            ProviderScope(
              overrides: [
                youtubeServiceProvider.overrideWithValue(fakeService),
              ],
              child: const MaterialApp(home: ChannelsPage()),
            ),
          );
          await tester.pumpAndSettle();

          // 1. AppBar leading back button.
          final backButton = find.ancestor(
            of: find.byIcon(Icons.arrow_back),
            matching: find.byType(LabeledIconButton),
          );
          expect(backButton, findsOneWidget);
          expect(
            tester.getSemantics(backButton),
            matchesSemantics(
              tooltip: '返回影片清單',
              isButton: true,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true,
              hasFocusAction: true,
              isFocusable: true,
            ),
          );

          // 2. Distinct channel-specific delete buttons without duplicate tooltip semantics.
          final deleteButtons = find.ancestor(
            of: find.byIcon(Icons.delete_outline),
            matching: find.byType(LabeledIconButton),
          );
          expect(deleteButtons, findsNWidgets(2));

          expect(
            tester.getSemantics(deleteButtons.at(0)),
            matchesSemantics(
              label: '刪除 Rust 官方頻道',
              tooltip: '',
              isButton: true,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true,
              hasFocusAction: true,
              isFocusable: true,
            ),
          );
          expect(
            tester.getSemantics(deleteButtons.at(1)),
            matchesSemantics(
              label: '刪除 Flutter 官方',
              tooltip: '',
              isButton: true,
              hasEnabledState: true,
              isEnabled: true,
              hasTapAction: true,
              hasFocusAction: true,
              isFocusable: true,
            ),
          );

          // 3. Search candidates render SemanticActionTile.
          final textField = find.byType(TextField);
          await tester.ensureVisible(textField);
          await tester.pumpAndSettle();
          await tester.enterText(textField, '科學');
          await tester.testTextInput.receiveAction(TextInputAction.done);
          await tester.pumpAndSettle();

          await tester.drag(find.byType(ListView), const Offset(0, -400));
          await tester.pumpAndSettle();

          final candidateTiles = find.byType(SemanticActionTile);
          expect(candidateTiles, findsNWidgets(2));

          // Unsubscribed candidate announces subscribe action + details, and excludes add icon.
          expect(
            tester.getSemantics(candidateTiles.at(0)),
            matchesSemantics(
              label: '加入訂閱：新科學頻道\n新科學頻道\n@NewSci · 10萬位訂閱者 · 科普影片',
              isButton: true,
              hasEnabledState: true,
              isEnabled: true,
              hasSelectedState: true,
              hasTapAction: true,
              hasFocusAction: true,
              isFocusable: true,
            ),
          );
          expect(
            find.ancestor(
              of: find.byIcon(Icons.add_circle_outline),
              matching: find.byType(ExcludeSemantics),
            ),
            findsWidgets,
          );

          // Already-subscribed candidate preserves the '已訂閱' chip and is not a subscribe button.
          final subscribedSemantics = tester.getSemantics(candidateTiles.at(1));
          expect(subscribedSemantics.label, contains('Rust 官方頻道'));
          expect(subscribedSemantics.label, isNot(contains('加入訂閱：')));
          expect(find.text('已訂閱'), findsOneWidget);
        } finally {
          handle.dispose();
        }
      },
    );
  });
}
