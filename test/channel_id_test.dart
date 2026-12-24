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

  group('isValidChannelId', () {
    test('accepts valid 24-character UC channel IDs', () {
      expect(isValidChannelId('UCuHHKbwC0TWjeqxbqdO-N_g'), isTrue);
      expect(isValidChannelId('  UCaaaaaaaaaaaaaaaaaaaaaa  '), isTrue);
    });

    test('rejects injected, short, or non-UC IDs', () {
      expect(
        isValidChannelId('UCaaaaaaaaaaaaaaaaaaaaaa&extra=marker'),
        isFalse,
      );
      expect(isValidChannelId('UCaaaaaaaaaaaaaaaaaaaaa'), isFalse);
      expect(isValidChannelId('PLaaaaaaaaaaaaaaaaaaaaaa'), isFalse);
      expect(isValidChannelId(''), isFalse);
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
