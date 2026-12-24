import 'package:flutter_rust_demo/view/widgets/accessible_status_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('AccessibleLoadingIndicator', () {
    testWidgets('sets semanticsLabel and liveRegion by default', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: AccessibleLoadingIndicator(label: '正在載入內容')),
          ),
        );

        final indicator = tester.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        );
        expect(indicator.semanticsLabel, '正在載入內容');

        final node = tester.getSemantics(
          find.byType(AccessibleLoadingIndicator),
        );
        expect(node.label, '正在載入內容');
        expect(node.flagsCollection.isLiveRegion, isTrue);
      } finally {
        handle.dispose();
      }
    });

    testWidgets('omits liveRegion when liveRegion is false', (tester) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(
              body: AccessibleLoadingIndicator(
                label: '正在搜尋頻道',
                liveRegion: false,
                size: 18,
                strokeWidth: 2,
              ),
            ),
          ),
        );

        final indicator = tester.widget<CircularProgressIndicator>(
          find.byType(CircularProgressIndicator),
        );
        expect(indicator.semanticsLabel, '正在搜尋頻道');
        expect(indicator.strokeWidth, 2);

        final node = tester.getSemantics(
          find.byType(CircularProgressIndicator),
        );
        expect(node.label, '正在搜尋頻道');
        expect(node.flagsCollection.isLiveRegion, isFalse);
        expect(find.bySemanticsLabel('正在搜尋頻道'), findsOneWidget);
      } finally {
        handle.dispose();
      }
    });

    test('asserts on empty label', () {
      expect(() => AccessibleLoadingIndicator(label: ''), throwsAssertionError);
    });
  });

  group('LiveStatusRegion', () {
    testWidgets('wraps message text in a live region semantics container', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      try {
        await tester.pumpWidget(
          const MaterialApp(
            home: Scaffold(body: LiveStatusRegion(message: '目前沒有資料')),
          ),
        );

        final node = tester.getSemantics(find.byType(LiveStatusRegion));
        expect(node.label, '目前沒有資料');
        expect(node.flagsCollection.isLiveRegion, isTrue);
      } finally {
        handle.dispose();
      }
    });

    test('asserts on empty message', () {
      expect(() => LiveStatusRegion(message: ''), throwsAssertionError);
    });
  });

  group('AccessibleErrorView', () {
    testWidgets(
      'marks only the error message as liveRegion and keeps retry button outside',
      (tester) async {
        final handle = tester.ensureSemantics();
        var retried = false;
        try {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: AccessibleErrorView(
                  message: '網路連線逾時',
                  onRetry: () => retried = true,
                ),
              ),
            ),
          );

          final statusNode = tester.getSemantics(find.byType(LiveStatusRegion));
          expect(statusNode.label, '網路連線逾時');
          expect(statusNode.flagsCollection.isLiveRegion, isTrue);

          final buttonFinder = find.byType(FilledButton);
          final buttonNode = tester.getSemantics(buttonFinder);
          expect(buttonNode.label, '重試');
          expect(buttonNode.flagsCollection.isLiveRegion, isFalse);

          await tester.tap(buttonFinder);
          expect(retried, isTrue);
        } finally {
          handle.dispose();
        }
      },
    );

    test('asserts on empty message or retryLabel', () {
      expect(
        () => AccessibleErrorView(message: '', onRetry: () {}),
        throwsAssertionError,
      );
      expect(
        () =>
            AccessibleErrorView(message: '錯誤', retryLabel: '', onRetry: () {}),
        throwsAssertionError,
      );
    });
  });
}
