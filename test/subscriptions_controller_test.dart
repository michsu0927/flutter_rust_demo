import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_rust_demo/config/subscriptions_config.dart';
import 'package:flutter_rust_demo/controller/subscriptions_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const validId1 = 'UCaaaaaaaaaaaaaaaaaaaaaa';
  const validId2 = 'UCbbbbbbbbbbbbbbbbbbbbbb';
  const injectedId = 'UCaaaaaaaaaaaaaaaaaaaaaa&extra=marker';

  group('SubscriptionsController validation', () {
    test('addChannelById rejects invalid channel IDs and does not persist', () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(subscriptionsProvider.future);
      final notifier = container.read(subscriptionsProvider.notifier);

      for (final invalid in [
        injectedId,
        'UC123',
        'PLaaaaaaaaaaaaaaaaaaaaaa',
        '',
        '   ',
      ]) {
        final error = await notifier.addChannelById(invalid, name: 'Bad');
        expect(error, isNotNull, reason: 'Expected error for "$invalid"');
      }

      final channels = container.read(subscriptionsProvider).value!;
      expect(channels.length, seedChannels.length);

      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('user_channels_v2'), isNull);
      expect(prefs.getStringList('user_channel_ids'), isNull);
    });

    test('addChannelById accepts valid channel IDs and trims whitespace', () async {
      SharedPreferences.setMockInitialValues({});
      final container = ProviderContainer();
      addTearDown(container.dispose);

      await container.read(subscriptionsProvider.future);
      final notifier = container.read(subscriptionsProvider.notifier);

      final error = await notifier.addChannelById(
        '  $validId1  ',
        name: 'Test Channel',
      );
      expect(error, isNull);

      final channels = container.read(subscriptionsProvider).value!;
      final added = channels.where((c) => !c.isSeed).toList();
      expect(added.length, 1);
      expect(added.first.channelId, validId1);
      expect(added.first.name, 'Test Channel');
    });

    test('_readUserChannels skips invalid entries in user_channels_v2', () async {
      SharedPreferences.setMockInitialValues({
        'user_channels_v2': jsonEncode([
          {'name': 'Injected', 'channelId': injectedId},
          {'name': 'Too Short', 'channelId': 'UC123'},
          {'name': 'Valid One', 'channelId': validId1},
          {'name': '  ', 'channelId': '  $validId2  '},
        ]),
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final channels = await container.read(subscriptionsProvider.future);
      final userChannels = channels.where((c) => !c.isSeed).toList();
      expect(userChannels.map((c) => c.channelId), [validId1, validId2]);
      expect(userChannels.map((c) => c.name), ['Valid One', validId2]);
    });

    test('_readUserChannels skips invalid entries in legacy user_channel_ids', () async {
      SharedPreferences.setMockInitialValues({
        'user_channel_ids': [
          injectedId,
          'PLaaaaaaaaaaaaaaaaaaaaaa',
          validId1,
          ' $validId2 ',
        ],
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final channels = await container.read(subscriptionsProvider.future);
      final userChannels = channels.where((c) => !c.isSeed).toList();
      expect(userChannels.map((c) => c.channelId), [validId1, validId2]);
    });
  });
}
