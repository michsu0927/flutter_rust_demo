import 'package:flutter_rust_demo/config/subscriptions_config.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('extractChannelId', () {
    test('accepts a bare channel ID', () {
      expect(
        extractChannelId('UCuHHKbwC0TWjeqxbqdO-N_g'),
        'UCuHHKbwC0TWjeqxbqdO-N_g',
      );
    });

    test('extracts from a channel URL', () {
      expect(
        extractChannelId(
          'https://www.youtube.com/channel/UCFtEEv80fQVKkD4h1PF-Xqw',
        ),
        'UCFtEEv80fQVKkD4h1PF-Xqw',
      );
    });

    test('rejects @handle and junk', () {
      expect(extractChannelId('@microsoft'), isNull);
      expect(extractChannelId('hello'), isNull);
      expect(extractChannelId(''), isNull);
    });
  });

  test('seed channels are the user-chosen defaults', () {
    expect(seedChannels.map((c) => c.channelId), [
      'UCuHHKbwC0TWjeqxbqdO-N_g',
      'UCFtEEv80fQVKkD4h1PF-Xqw',
    ]);
    expect(maxUserChannels, 5);
  });
}
